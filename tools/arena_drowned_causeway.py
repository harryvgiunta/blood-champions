"""Blender --background --python-exit-code 1 --python tools/arena_drowned_causeway.py

Authors The Drowned Causeway (Flooded Sea-Fort) arena:
  - assets/world/arenas/drowned_causeway.glb
  - assets/world/arenas/drowned_causeway.json
  - .runtime/drowned_causeway_arena/{overview,eye_level,wreck_detail}.png
"""
from __future__ import annotations

from collections import defaultdict
from math import atan2, cos, hypot, pi, sin, sqrt, tau
from pathlib import Path
import sys

import bpy
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import (  # noqa: E402
    ROOT,
    Arena,
    Surface,
    boundary_loops,
    densify,
    godot,
    inside,
    octagon,
)

XZ_SCALE = 1.7320508
WATER_Y = 0.24
INV_SQRT2 = 0.7071067811865475

# Elongated octagonal sea-fort basin (Blender Z-up metres, +Y north / -Y south).
OUTER_POLY = [
    (-18.0, -38.0),
    (18.0, -38.0),
    (34.0, -24.0),
    (34.0, 22.0),
    (20.0, 38.0),
    (-20.0, 38.0),
    (-34.0, 22.0),
    (-34.0, -24.0),
]

# Lateral wave-breach channels (Blender Y center, half-width) aligned with West/East breaches.
WAVE_LANES_BLENDER = [
    ("south", -17.0, 4.6),
    ("mid", 0.0, 5.2),
    ("north", 16.5, 4.6),
]

# Castings scaled horizontally by XZ_SCALE in drowned_causeway.gd so spans match walls.
SPAN_GROUPS = {"Bastion", "Arch"}


def d_oct(x: float, y: float) -> float:
    ax, ay = abs(x), abs(y)
    return max(ax, ay, (ax + ay) * INV_SQRT2)


def clip_x_at_y(y: float) -> float:
    if y <= -24.0:
        t = (y + 38.0) / 14.0
        return 18.0 + 16.0 * max(0.0, min(1.0, t))
    if y >= 22.0:
        t = (y - 22.0) / 16.0
        return 34.0 - 14.0 * max(0.0, min(1.0, t))
    return 34.0


def floor_z(x: float, y: float) -> float:
    """Exact piecewise-planar floor height: dry Entry & North Bastion, flooded court, raised central dais."""
    if y <= -28.0:
        return 0.34
    if y < -24.0:
        return 0.34 * (-24.0 - y) / 4.0
    if y >= 26.0:
        return 0.34
    if y > 22.0:
        return 0.34 * (y - 22.0) / 4.0
    d = d_oct(x, y)
    if d <= 9.5:
        return 0.28
    if d < 12.5:
        return 0.28 * (12.5 - d) / 3.0
    return 0.0


def _in_wave_breach(x: float, y: float) -> bool:
    if abs(x) < 33.2:
        return False
    for _lane_id, cy, hw in WAVE_LANES_BLENDER:
        if abs(y - cy) <= hw - 0.15:
            return True
    return False


def _build_floor_surface() -> Surface:
    """Constrained planar triangulation with exact crease edges along ramps & octagonal dais."""
    x28 = clip_x_at_y(-28.0)
    x26 = clip_x_at_y(26.0)
    # Include exact crease intersection vertices along the outer octagonal perimeter.
    outer = [
        (-18.0, -38.0), (18.0, -38.0),
        (x28, -28.0), (34.0, -24.0),
        (34.0, -21.6), (34.0, -12.4),
        (34.0, -5.2), (34.0, 5.2),
        (34.0, 11.9), (34.0, 21.1),
        (34.0, 22.0), (x26, 26.0),
        (20.0, 38.0), (-20.0, 38.0),
        (-x26, 26.0), (-34.0, 22.0),
        (-34.0, 21.1), (-34.0, 11.9),
        (-34.0, 5.2), (-34.0, -5.2),
        (-34.0, -12.4), (-34.0, -21.6),
        (-34.0, -24.0), (-x28, -28.0),
    ]
    points: list[Vector] = []
    edges: list[tuple[int, int]] = []
    pt_map: dict[tuple[int, int], int] = {}

    def add_pt(p: tuple[float, float]) -> int:
        key = (round(p[0] * 10000), round(p[1] * 10000))
        if key not in pt_map:
            pt_map[key] = len(points)
            points.append(Vector((p[0], p[1])))
        return pt_map[key]

    def add_seg(a: tuple[float, float], b: tuple[float, float], spacing: float = 2.0) -> None:
        dist = hypot(b[0] - a[0], b[1] - a[1])
        steps = max(1, int(dist / spacing + 0.999))
        prev = add_pt(a)
        for k in range(1, steps + 1):
            t = k / steps
            cur = add_pt((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            if cur != prev:
                edges.append((prev, cur))
            prev = cur

    for a, b in zip(outer, outer[1:] + outer[:1]):
        add_seg(a, b, spacing=1.6)

    # Exact ramp crease lines across the full width of the fort.
    for y_line in (-28.0, -24.0, 22.0, 26.0):
        xm = clip_x_at_y(y_line)
        add_seg((-xm, y_line), (xm, y_line), spacing=2.0)

    # Exact central dais flat octagon (r = 9.5) and ramp-toe octagon (r = 12.5) + 8 radial spokes.
    oct_in = octagon(9.5)
    oct_out = octagon(12.5)
    for poly in (oct_in, oct_out):
        for a, b in zip(poly, poly[1:] + poly[:1]):
            add_seg(a, b, spacing=1.6)
    for a, b in zip(oct_in, oct_out):
        add_seg(a, b, spacing=1.5)

    # Interior Steiner grid (kept clear of crease edges so CDT avoids slivers).
    spacing = 2.6
    for ix in range(-14, 15):
        for iy in range(-15, 16):
            p = (ix * spacing, iy * spacing)
            if not inside(p, OUTER_POLY):
                continue
            # Keep clear of horizontal creases & dais rings & outer boundary
            if any(abs(p[1] - yc) < 0.55 for yc in (-38.0, -28.0, -24.0, 22.0, 26.0, 38.0)):
                continue
            if abs(abs(p[0]) - clip_x_at_y(p[1])) < 0.75:
                continue
            d = d_oct(p[0], p[1])
            if abs(d - 9.5) < 0.55 or abs(d - 12.5) < 0.55:
                continue
            add_pt(p)

    verts, _, faces, *_ = delaunay_2d_cdt(points, edges, [], 0, 1e-5)
    surface = Surface()
    for face in faces:
        if len(face) != 3:
            raise ValueError("CDT must return triangles")
        tri = [verts[i] for i in face]
        area2 = abs(
            (tri[1].x - tri[0].x) * (tri[2].y - tri[0].y)
            - (tri[1].y - tri[0].y) * (tri[2].x - tri[0].x)
        )
        longest = max((tri[i] - tri[(i + 1) % 3]).length for i in range(3))
        if area2 <= longest * 0.0002:
            continue
        cx = sum(p.x for p in tri) / 3.0
        cy = sum(p.y for p in tri) / 3.0
        if not inside((cx, cy), OUTER_POLY):
            continue
        pts3 = [(p.x, p.y, floor_z(p.x, p.y)) for p in tri]
        a, b, c = pts3
        if (Vector(b) - Vector(a)).cross(Vector(c) - Vector(a)).z < 0:
            b, c = c, b
        surface.triangle(a, b, c)
    return surface


def plan(arena: Arena) -> None:
    deck = _build_floor_surface()
    arena.mesh("FloorCauseway", deck, floor=True)
    loop, = boundary_loops(deck)

    guard = Surface()
    skirt = Surface()
    profiles = []
    n = len(loop)
    for i, p in enumerate(loop):
        p_prev = loop[i - 1]
        p_next = loop[(i + 1) % n]
        u = Vector((p[0] - p_prev[0], p[1] - p_prev[1], 0.0)).normalized()
        v = Vector((p_next[0] - p[0], p_next[1] - p[1], 0.0)).normalized()
        t = (u + v).normalized()
        denom = max(0.45, t.dot(v))
        out = Vector((t.y, -t.x, 0.0)) / denom

        if i % 4 == 0:
            contact = (Vector(p) + Vector(p_next)) * 0.5
            arena.boundary.append(tuple(contact))
            arena.dressing.append(tuple(contact + Vector((v.y * 0.8, -v.x * 0.8, 7.5))))

        fz = p[2]
        if _in_wave_breach(p[0], p[1]):
            # Deeply submerged drainage sluice channel so black tidewater & surge waves flow cleanly through!
            wall_h = -0.52
        elif p[1] <= -36.0:
            # Slightly lower southern parapet for dramatic open approach vista from Entry.
            wall_h = 1.05 + 0.12 * sin(p[0] * 0.45)
        else:
            # Weathered sea-fort curtain parapet with irregular storm-battered crenellation.
            cren = 0.24 if int(abs(p[0] + p[1]) * 0.42) % 2 == 0 else -0.10
            wall_h = 1.35 + cren

        base_xy = Vector((p[0], p[1], 0.0))
        ring_pts = [
            # [0..1] BoundaryWard continuous invisible collision wall
            base_xy + Vector((0.0, 0.0, -0.50)),
            base_xy + Vector((0.0, 0.0, 9.00)),
            # [2..11] SeaSkirt visible battered coastal granite seawall + deep foundation
            base_xy + Vector((0.0, 0.0, fz)),
            base_xy + Vector((0.0, 0.0, fz + wall_h)),
            base_xy + out * 0.14 + Vector((0.0, 0.0, fz + wall_h + 0.14)),
            base_xy + out * 0.96 + Vector((0.0, 0.0, fz + wall_h + 0.14)),
            base_xy + out * 1.14 + Vector((0.0, 0.0, fz + wall_h - 0.10)),
            base_xy + out * 1.32 + Vector((0.0, 0.0, max(-0.20, fz + wall_h * 0.42))),
            base_xy + out * 2.05 + Vector((0.0, 0.0, -0.48)),
            base_xy + out * 2.65 + Vector((0.0, 0.0, -0.78)),
            base_xy + out * 3.45 + Vector((0.0, 0.0, -4.50)),
            base_xy + out * (-1.15) + Vector((0.0, 0.0, -4.50)),
        ]
        profiles.append(ring_pts)

    for a, b in zip(profiles, profiles[1:] + profiles[:1]):
        guard.quad(a[0], a[1], b[1], b[0])
        for j in range(2, len(a) - 1):
            skirt.quad(a[j], a[j + 1], b[j + 1], b[j])

    arena.mesh("BoundaryWard", guard)
    arena.mesh("SeaSkirt", skirt)

    # Required 6 gameplay markers — all on exact flat plateaus.
    markers = {
        "Entry": (0.0, -32.0, floor_z(0.0, -32.0)),
        "Safe": (0.0, -6.0, floor_z(0.0, -6.0)),
        "Reward": (0.0, 0.0, floor_z(0.0, 0.0)),
        "Gate0": (-7.0, 29.0, floor_z(-7.0, 29.0)),
        "Gate1": (0.0, 29.0, floor_z(0.0, 29.0)),
        "Gate2": (7.0, 29.0, floor_z(7.0, 29.0)),
    }
    for label, pt in markers.items():
        arena.marker(label, pt)

    # 19 well-distributed navigation verification points covering entry, ramps, flooded flats, dais & bastion.
    nav_xy = [
        (0.0, -32.0), (-10.0, -32.0), (10.0, -32.0),
        (0.0, -26.0), (-16.0, -17.0), (0.0, -17.0), (16.0, -17.0),
        (-22.0, 0.0), (-11.0, 0.0), (0.0, 0.0), (11.0, 0.0), (22.0, 0.0),
        (-16.0, 16.5), (0.0, 16.5), (16.0, 16.5), (0.0, 24.0),
        (-10.0, 29.0), (0.0, 29.0), (10.0, 29.0),
    ]
    arena.nav = [(x, y, floor_z(x, y)) for x, y in nav_xy]


# ---------------------------------------------------------------------------
# Reusable sculptural solid builders (metric UVs, outward winding, closed caps)
# ---------------------------------------------------------------------------

def sweep(mesh: Surface, rings: list[list[tuple[float, float, float]]], cap_start=True, cap_end=True) -> None:
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            mesh.quad(a[i - 1], a[i], b[i], b[i - 1])
    if cap_start:
        for i in range(1, n - 1):
            mesh.triangle(rings[0][0], rings[0][i + 1], rings[0][i])
    if cap_end:
        for i in range(1, n - 1):
            mesh.triangle(rings[-1][0], rings[-1][i], rings[-1][i + 1])


def turned(mesh: Surface, x: float, y: float, profile: list[tuple[float, float]], n: int = 8, phase: float = 0.5) -> None:
    angles = [tau * (j + phase) / n for j in range(n)]
    sweep(mesh, [[(x + r * cos(t), y + r * sin(t), z) for t in angles] for z, r in profile])


def box(mesh: Surface, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> None:
    sweep(mesh, [
        [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)],
        [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)],
    ])


def tube(mesh: Surface, pts: list[Vector], radii: list[float], sides: int = 6) -> None:
    """Sweep a circular/polygonal cross-section along a 3D polyline."""
    rings = []
    prev_u = None
    for idx, p in enumerate(pts):
        if idx == 0:
            tangent = (pts[1] - pts[0]).normalized()
        elif idx == len(pts) - 1:
            tangent = (pts[-1] - pts[-2]).normalized()
        else:
            tangent = (pts[idx + 1] - pts[idx - 1]).normalized()
        if prev_u is None:
            ref = Vector((1, 0, 0)) if abs(tangent.x) < 0.85 else Vector((0, 1, 0))
            u = (ref - tangent * ref.dot(tangent)).normalized()
        else:
            u = (prev_u - tangent * prev_u.dot(tangent)).normalized()
        v = tangent.cross(u).normalized()
        prev_u = u
        r = radii[idx]
        ring = []
        for k in range(sides):
            ang = tau * k / sides
            q = p + (u * cos(ang) + v * sin(ang)) * r
            ring.append((q.x, q.y, q.z))
        rings.append(ring)
    sweep(mesh, rings)


def chain_strand(mesh: Surface, p0: Vector, p1: Vector, sag: float, links: int = 12, link_r: float = 0.14) -> None:
    """Catenary chain composed of alternating interlocked wrought-iron links."""
    chord = p1 - p0
    horiz = Vector((chord.x, chord.y, 0.0))
    fwd = horiz.normalized() if horiz.length > 1e-4 else Vector((1.0, 0.0, 0.0))
    side = Vector((-fwd.y, fwd.x, 0.0))
    for idx in range(links):
        t = (idx + 0.5) / links
        c = p0.lerp(p1, t) - Vector((0.0, 0.0, 4.0 * sag * t * (1.0 - t)))
        t_next = min(1.0, t + 0.04)
        c_next = p0.lerp(p1, t_next) - Vector((0.0, 0.0, 4.0 * sag * t_next * (1.0 - t_next)))
        tang = (c_next - c).normalized()
        up_n = side.cross(tang).normalized()
        axis_a = up_n if idx % 2 == 0 else side
        axis_b = tang
        # Four-bar diamond link loop
        r_a = link_r * 0.72
        r_b = link_r * 1.15
        thick = link_r * 0.24
        corners = [
            c + axis_b * r_b,
            c + axis_a * r_a,
            c - axis_b * r_b,
            c - axis_a * r_a,
        ]
        for a, b in zip(corners, corners[1:] + corners[:1]):
            tube(mesh, [a, b], [thick, thick], sides=4)


# ---------------------------------------------------------------------------
# Local Master Castings (<Group>_<Material>)
# ---------------------------------------------------------------------------

def build_bastion(kit: dict[str, Surface]) -> None:
    """Crumbling sea-fort watchtower & crenellated merlon wings rooted at z = -3.8 m."""
    stone, iron = kit["Stone"], kit["Iron"]
    # Main battered octagonal sea-fort tower drum + corbelled parapet cornice
    turned(stone, 0.0, 0.0, [
        (-3.80, 4.45), (-1.40, 3.95), (0.30, 3.55), (2.40, 3.20),
        (6.40, 2.82), (6.85, 3.28), (7.45, 3.32), (7.60, 2.95),
    ], n=8)
    # Recessed inner battlement floor cap
    turned(stone, 0.0, 0.0, [(7.20, 2.55), (7.42, 2.55)], n=8)

    # Storm-battered staggered stone merlons around the tower crown (ruined broken heights!)
    merlon_heights = [2.15, 1.45, 2.35, 0.85, 2.05, 1.75, 0.65, 2.20]
    for i, mh in enumerate(merlon_heights):
        ang = tau * (i + 0.5) / 8.0
        cx, cy = 2.65 * cos(ang), 2.65 * sin(ang)
        ux, uy = cos(ang), sin(ang)
        tx, ty = -sin(ang), cos(ang)
        w, d = 0.78, 0.42
        z0, z1 = 7.35, 7.35 + mh
        ring0 = [
            (cx - tx * w - ux * d, cy - ty * w - uy * d, z0),
            (cx + tx * w - ux * d, cy + ty * w - uy * d, z0),
            (cx + tx * w + ux * d, cy + ty * w + uy * d, z0),
            (cx - tx * w + ux * d, cy - ty * w + uy * d, z0),
        ]
        # Broken chamfered top crown
        ring1 = [
            (cx - tx * (w * 0.88) - ux * (d * 0.85), cy - ty * (w * 0.88) - uy * (d * 0.85), z1),
            (cx + tx * (w * 0.88) - ux * (d * 0.85), cy + ty * (w * 0.88) - uy * (d * 0.85), z1 - 0.14),
            (cx + tx * (w * 0.88) + ux * (d * 0.85), cy + ty * (w * 0.88) + uy * (d * 0.85), z1 - 0.14),
            (cx - tx * (w * 0.88) + ux * (d * 0.85), cy - ty * (w * 0.88) + uy * (d * 0.85), z1),
        ]
        sweep(stone, [ring0, ring1])

    # Flanking battered buttress ribs
    for i in range(4):
        ang = i * pi * 0.5
        bx, by = 3.15 * cos(ang), 3.15 * sin(ang)
        turned(stone, bx, by, [(-3.60, 1.35), (0.20, 1.05), (4.60, 0.72), (5.50, 0.25)], n=6)

    # Forged iron reinforcing bands around tower drum & storm-beacon gibbet arm
    for hz, hr in ((1.60, 3.36), (4.40, 3.04), (6.50, 2.94)):
        turned(iron, 0.0, 0.0, [(hz - 0.12, hr), (hz + 0.12, hr)], n=8)
    # Rusted iron beacon gibbet jutting from parapet
    tube(iron, [Vector((0.0, 2.1, 7.2)), Vector((0.0, 2.1, 10.6)), Vector((0.0, 3.6, 10.8))],
         [0.14, 0.12, 0.09], sides=6)
    tube(iron, [Vector((0.0, 2.1, 9.2)), Vector((0.0, 3.1, 10.6))], [0.09, 0.08], sides=5)
    # Hanging iron storm-cage lantern frame
    turned(iron, 0.0, 3.45, [(9.25, 0.18), (9.55, 0.42), (10.15, 0.45), (10.45, 0.20), (10.75, 0.08)], n=6)


def build_wreck_hull(kit: dict[str, Surface]) -> None:
    """Dramatic wrecked wooden carrack ship hull jammed into breakwater (deeply rooted z = -3.6 m)."""
    oak, iron = kit["Oak"], kit["Iron"]
    roll = 0.26  # ~15 deg shipwreck list
    cr, sr = cos(roll), sin(roll)

    def xform(x: float, y: float, z: float) -> tuple[float, float, float]:
        # Roll around longitudinal Y axis + slight pitch down toward stern
        z_p = z + y * 0.075
        rx = x * cr - z_p * sr
        rz = x * sr + z_p * cr
        return (rx, y, rz)

    # Longitudinal carrack hull stations: (y, half_beam, keel_z, port_gunwale_z, stbd_gunwale_z)
    # Broken unevenly along starboard so internal structural oak ribs burst dramatically into view!
    stations = [
        (-7.4, 1.35, -3.4, 2.4, 1.5),
        (-5.2, 2.45, -3.5, 3.6, 2.2),
        (-2.4, 2.95, -3.6, 4.1, 2.6),
        (0.5, 3.05, -3.5, 4.2, 3.4),
        (3.2, 2.65, -3.2, 4.6, 3.9),
        (5.6, 1.75, -2.5, 5.2, 4.6),
        (7.4, 0.72, -1.2, 5.8, 5.4),
        (8.6, 0.18, 0.8, 6.2, 6.0),
    ]

    # Build thick solid outer+inner curved hull planking shell for BOTH port (-X) and starboard (+X)
    thick = 0.34
    for side in (-1.0, 1.0):
        # 5 profile points from keel up to gunwale on outer skin, returning down inner skin
        rings = []
        for y, beam, kz, zp, zs in stations:
            gz = zp if side < 0 else zs
            h = gz - kz
            outer_pts = []
            inner_pts = []
            for k in range(5):
                f = k / 4.0
                # Classic bulbous carrack tumblehome cross-section
                b = beam * sin(f * pi * 0.68 + 0.22)
                if k == 0:
                    b = 0.18
                z = kz + h * f
                outer_pts.append(xform(side * b, y, z))
                ib = max(0.02, b - thick)
                iz = z + (thick if k == 0 else 0.0)
                inner_pts.append(xform(side * ib, y, iz))
            ring = outer_pts + inner_pts[::-1]
            if side < 0:
                ring = ring[::-1]
            rings.append(ring)
        sweep(oak, rings)

    # Heavy curved stempost, keel & broken bowsprit spar
    keel_pts = [Vector(xform(0.0, y, kz)) for y, _, kz, _, _ in stations] + [
        Vector(xform(0.0, 9.6, 4.6)),
        Vector(xform(0.0, 11.4, 6.4)),
    ]
    keel_r = [0.42, 0.44, 0.45, 0.45, 0.42, 0.38, 0.32, 0.26, 0.24, 0.18]
    tube(oak, keel_pts, keel_r, sides=6)

    # Exposed curved structural ship ribs rising above broken starboard & port gunwales
    for y, beam, kz, zp, zs in stations[1:7]:
        for side in (-1.0, 1.0):
            gz = (zp if side < 0 else zs) + (0.85 if side > 0 else 0.55)
            rib_pts = []
            for k in range(6):
                f = k / 5.0
                b = max(0.15, (beam - 0.16) * sin(f * pi * 0.68 + 0.22))
                z = kz + 0.35 + (gz - kz) * f
                rib_pts.append(Vector(xform(side * b, y, z)))
            tube(oak, rib_pts, [0.16, 0.16, 0.15, 0.14, 0.13, 0.09], sides=5)

    # Canted splintered deck beams & broken forecastle deck planks
    for y_beam in (-4.2, -1.6, 1.2, 3.8, 5.8):
        half_w = 2.45 if abs(y_beam) < 3.5 else 1.55
        p_a = Vector(xform(-half_w, y_beam, 2.25))
        p_b = Vector(xform(half_w * 0.85, y_beam, 2.15))
        tube(oak, [p_a, p_b], [0.18, 0.16], sides=4)
    # Forecastle deck wedge
    deck_rings = []
    for y, hw in ((2.6, 2.35), (5.2, 1.60), (7.0, 0.68)):
        deck_rings.append([
            xform(-hw, y, 2.55), xform(hw, y, 2.55),
            xform(hw, y, 2.22), xform(-hw, y, 2.22),
        ])
    sweep(oak, deck_rings)

    # Snapped tilting mainmast + splintered cross-yard arm + crow's-nest ring
    mast_pts = [
        Vector(xform(0.0, 0.2, -3.2)),
        Vector(xform(0.0, 0.2, 2.4)),
        Vector(xform(0.35, 0.35, 6.8)),
        Vector(xform(0.95, 0.55, 11.4)),
    ]
    tube(oak, mast_pts, [0.46, 0.42, 0.34, 0.22], sides=8)
    # Broken cross-yard spar wedged diagonally across mast
    yard_a = Vector(xform(-4.2, 0.8, 7.6))
    yard_b = Vector(xform(3.4, -0.3, 5.8))
    tube(oak, [yard_a, yard_b], [0.11, 0.14], sides=6)
    # Crow's-nest timber basket around mast
    nest_c = Vector(xform(0.62, 0.44, 8.8))
    turned(oak, nest_c.x, nest_c.y, [(nest_c.z - 0.45, 0.72), (nest_c.z + 0.35, 0.92), (nest_c.z + 0.42, 0.78)], n=8)

    # Iron hull strapping bands, mast hoops, giant rusted bow anchor & hanging chain
    for y_band, bw, kz, gz in ((-2.4, 3.04, -1.8, 3.3), (3.2, 2.74, -1.4, 4.1), (6.0, 1.55, -0.8, 4.7)):
        pts = []
        for k in range(7):
            f = k / 6.0
            ang = -pi * 0.55 + pi * 1.10 * f
            x = bw * sin(ang)
            z = kz + (gz - kz) * (1.0 - cos(ang)) * 0.55
            pts.append(Vector(xform(x, y_band, z)))
        tube(iron, pts, [0.10] * len(pts), sides=4)

    for z_h, r_h in ((3.6, 0.44), (6.5, 0.38), (9.4, 0.31)):
        hc = Vector(xform(0.0 + (z_h - 2.4) * 0.10, 0.2 + (z_h - 2.4) * 0.03, z_h))
        turned(iron, hc.x, hc.y, [(hc.z - 0.12, r_h), (hc.z + 0.12, r_h)], n=8)

    # Giant rusted ship anchor suspended off the starboard prow
    ap = Vector(xform(1.45, 6.8, 3.8))
    tube(iron, [ap + Vector((0, 0, 1.2)), ap - Vector((0, 0, 1.9))], [0.14, 0.18], sides=6)
    tube(iron, [ap + Vector((-0.85, 0, 0.85)), ap + Vector((0.85, 0, 0.85))], [0.11, 0.11], sides=5)
    # Curved twin anchor flukes
    tube(iron, [
        ap + Vector((-1.15, 0, -1.05)),
        ap + Vector((-0.55, 0, -1.78)),
        ap + Vector((0.0, 0, -1.92)),
        ap + Vector((0.55, 0, -1.78)),
        ap + Vector((1.15, 0, -1.05)),
    ], [0.08, 0.15, 0.19, 0.15, 0.08], sides=5)
    chain_strand(iron, Vector(xform(0.55, 7.6, 5.2)), ap + Vector((0, 0, 1.2)), sag=0.45, links=7, link_r=0.14)


def build_arch(kit: dict[str, Surface]) -> None:
    """Weathered gothic-maritime sea-gate arch (>= 7.5 m clearance) with portcullis teeth & anchor chains."""
    stone, iron = kit["Stone"], kit["Iron"]
    span = 5.4
    spring = 6.2
    crown_in = 9.4  # Underside keystone = 9.4 m (>= 7.5 m!)

    # Twin battered sea-fort piers rooted deeply down to z = -3.6 m
    for side in (-1.0, 1.0):
        px = side * span
        turned(stone, px, 0.0, [
            (-3.60, 1.95), (-1.20, 1.72), (0.35, 1.48), (1.10, 1.32),
            (spring - 0.35, 1.18), (spring + 0.15, 1.42), (spring + 0.45, 1.22),
            (crown_in + 1.45, 1.15), (crown_in + 1.95, 1.38), (crown_in + 2.35, 1.10),
        ], n=8)
        # Cutwater nose buttresses facing front & back
        for fy in (-1.35, 1.35):
            turned(stone, px, fy, [(-3.40, 0.92), (0.50, 0.72), (4.80, 0.48), (6.00, 0.12)], n=6)

    # Pointed/segmental masonry arch voussoir ring spanning between the piers
    steps = 14
    arch_rings = []
    for k in range(steps + 1):
        t = k / steps
        ang = pi * (1.0 - t)  # pi (left) -> 0 (right)
        # Slightly pointed gothic-maritime arch curve
        x_in = (span - 0.95) * cos(ang)
        z_in = spring + (crown_in - spring) * (sin(ang) ** 0.84)
        rad_dir = Vector((cos(ang), 0.0, sin(ang))).normalized()
        thickness = 1.25 + 0.18 * sin(ang)
        x_out = x_in + rad_dir.x * thickness
        z_out = z_in + rad_dir.z * thickness
        depth = 1.08
        arch_rings.append([
            (x_in, -depth, z_in),
            (x_in, depth, z_in),
            (x_out, depth, z_out),
            (x_out, -depth, z_out),
        ])
    sweep(stone, arch_rings)

    # Upper spandrel wall & weathered crenellated parapet bridge across crown
    # Fill solid coursed spandrel wedges cleanly between the curved arch extrados and flat parapet!
    parapet_base = crown_in + 0.95
    for k in range(steps):
        t0, t1 = k / steps, (k + 1) / steps
        ang0, ang1 = pi * (1.0 - t0), pi * (1.0 - t1)
        def arch_out(ang: float) -> tuple[float, float]:
            xi = (span - 0.95) * cos(ang)
            zi = spring + (crown_in - spring) * (sin(ang) ** 0.84)
            rd = Vector((cos(ang), 0.0, sin(ang))).normalized()
            th = 1.15 + 0.16 * sin(ang)
            return xi + rd.x * th, zi + rd.z * th
        x0, z0 = arch_out(ang0)
        x1, z1 = arch_out(ang1)
        if min(z0, z1) < parapet_base - 0.05:
            za = min(z0, parapet_base - 0.02)
            zb = min(z1, parapet_base - 0.02)
            sp_d = 0.98
            # Closed solid wedge from arch extrados up to parapet underside
            sweep(stone, [
                [(x0, -sp_d, za), (x1, -sp_d, zb), (x1, -sp_d, parapet_base + 0.08), (x0, -sp_d, parapet_base + 0.08)],
                [(x0, sp_d, za), (x1, sp_d, zb), (x1, sp_d, parapet_base + 0.08), (x0, sp_d, parapet_base + 0.08)],
            ])

    box(stone, -span - 0.8, span + 0.8, -1.15, 1.15, crown_in + 0.95, crown_in + 1.75)
    # Central projecting keystone & broken merlon teeth along parapet top
    box(stone, -0.68, 0.68, -1.32, 1.32, crown_in - 0.25, crown_in + 1.45)
    for mx, mh in ((-4.2, 1.05), (-2.1, 0.85), (0.0, 1.25), (2.1, 0.72), (4.2, 1.10)):
        box(stone, mx - 0.65, mx + 0.65, -0.95, 0.95, crown_in + 1.70, crown_in + 1.70 + mh)

    # Corroded iron portcullis raised high inside arch (bottom teeth at z = 7.65 m -> >= 7.6 m clearance!)
    port_z0 = 7.65
    for bx in (-3.6, -2.4, -1.2, 0.0, 1.2, 2.4, 3.6):
        # Stop bar inside arch soffit
        f_x = min(0.99, abs(bx) / (span - 0.95))
        top_z = spring + (crown_in - spring) * ((1.0 - f_x * f_x) ** 0.42) + 0.35
        if top_z <= port_z0 + 0.25:
            continue
        turned(iron, bx, 0.0, [
            (port_z0 - 0.38, 0.02), (port_z0 + 0.06, 0.11),
            (top_z, 0.09),
        ], n=6)
    # Horizontal portcullis cross-bars
    for cz, cw in ((port_z0 + 0.28, 3.7), (port_z0 + 1.05, 3.1)):
        box(iron, -cw, cw, -0.11, 0.11, cz - 0.09, cz + 0.09)

    # Heavy rusted anchor chains draped along arch flanks & inner jambs
    for side in (-1.0, 1.0):
        p_top = Vector((side * (span - 1.15), -0.85, spring + 0.6))
        p_low = Vector((side * (span - 1.05), -0.95, 2.1))
        chain_strand(iron, p_top, p_low, sag=0.18, links=11, link_r=0.15)
        p_top_b = Vector((side * (span - 1.15), 0.85, spring + 0.6))
        p_low_b = Vector((side * (span - 1.05), 0.95, 2.1))
        chain_strand(iron, p_top_b, p_low_b, sag=0.18, links=11, link_r=0.15)
    # Overhead iron chain swag hung across the upper arch mouth (z >= 8.1 m)
    chain_strand(iron, Vector((-3.8, -1.05, 8.8)), Vector((3.8, -1.05, 8.8)), sag=0.95, links=16, link_r=0.13)


def build_brazier(kit: dict[str, Surface]) -> None:
    """Salt-crusted harbor fire-cresset brazier on broad stone plinth (z = -1.8..1.98 m)."""
    stone, iron, coals = kit["Stone"], kit["Iron"], kit["Coals"]
    turned(stone, 0.0, 0.0, [
        (-1.80, 1.15), (-0.40, 1.02), (0.18, 0.94), (0.38, 0.78),
        (0.82, 0.66), (0.98, 0.80), (1.12, 0.74),
    ], n=8)
    # Flared forged iron fire-bowl + bolted cage hoops + 8 curved iron ribs
    turned(iron, 0.0, 0.0, [
        (1.06, 0.56), (1.28, 0.68), (1.58, 0.84), (1.76, 0.90), (1.84, 0.82),
    ], n=8)
    for hz, hr in ((1.36, 0.74), (1.68, 0.92), (1.92, 0.96)):
        turned(iron, 0.0, 0.0, [(hz - 0.055, hr), (hz + 0.055, hr)], n=8)
    for k in range(8):
        ang = tau * k / 8.0
        pts = [
            Vector((0.60 * cos(ang), 0.60 * sin(ang), 1.02)),
            Vector((0.86 * cos(ang), 0.86 * sin(ang), 1.54)),
            Vector((0.98 * cos(ang), 0.98 * sin(ang), 1.98)),
            Vector((0.90 * cos(ang), 0.90 * sin(ang), 2.12)),
        ]
        tube(iron, pts, [0.065, 0.065, 0.06, 0.03], sides=5)
    # Glowing pitch-tar coal mound
    turned(coals, 0.0, 0.0, [(1.55, 0.72), (1.74, 0.74), (1.84, 0.52), (1.88, 0.22)], n=8)


def build_mortar_perch(kit: dict[str, Surface]) -> None:
    """Heavy cantilevered wall turret bracket centered under turret ring at (0, 0, 1.92).

    Front cantilevered lip faces +Y (Godot -Z). Rear buttress anchors deep into seawall
    along -Y (Godot +Z) down to z = -3.2 m for 100% solid physical support!
    """
    stone, iron = kit["Stone"], kit["Iron"]
    # Rear massive wall-anchored stone buttress pier (extends -0.4..-3.4 m into seawall, z = -3.2..2.2 m)
    box(stone, -1.65, 1.65, -3.40, -0.55, -3.20, 2.15)
    # Stepped corbel arches projecting forward from the rear buttress to support the turret deck
    for z0, z1, y_front, hw in (
        (-3.20, 0.15, 0.65, 1.45),
        (0.15, 0.85, 0.95, 1.40),
        (0.85, 1.48, 1.25, 1.38),
    ):
        box(stone, -hw, hw, -2.20, y_front, z0, z1)

    # Octagonal turret deck centered right at (0, 0) with top flat at z = 1.90 m
    turned(stone, 0.0, 0.0, [
        (1.32, 1.18), (1.55, 1.48), (1.90, 1.52), (1.92, 1.38),
    ], n=8)
    # Low curved stone parapet lip guarding rear half of deck
    for k in range(3):
        ang = pi + (k - 1) * 0.62  # centered at -Y (rear wall side)
        px, py = 1.35 * cos(ang), 1.35 * sin(ang)
        turned(stone, px, py, [(1.85, 0.42), (2.42, 0.36)], n=6)

    # Rusted cast-iron circular mortar swivel mounting ring seated flush on z = 1.90 m
    ring_pts = []
    for k in range(13):
        ang = tau * k / 12.0
        ring_pts.append(Vector((1.16 * cos(ang), 1.16 * sin(ang), 1.93)))
    tube(iron, ring_pts, [0.10] * len(ring_pts), sides=6)
    # 8 heavy bolt lugs around the swivel ring
    for k in range(8):
        ang = tau * k / 8.0
        turned(iron, 1.24 * cos(ang), 1.24 * sin(ang), [(1.86, 0.12), (2.06, 0.09)], n=6)
    # Twin diagonal forged iron tension struts bracing cantilevered front deck back to buttress
    for side in (-1.0, 1.0):
        tube(iron, [
            Vector((side * 1.18, -0.85, 0.10)),
            Vector((side * 1.10, 0.95, 1.48)),
        ], [0.11, 0.10], sides=6)
        # Iron anchor tie-plate bolted into masonry buttress
        box(iron, side * 1.05 - 0.18, side * 1.05 + 0.18, -1.05, -0.45, -0.15, 0.45)


def build_timber_piling(kit: dict[str, Surface]) -> None:
    """Cluster of 3 waterlogged oak harbor pilings lashed with rusted iron bands (z = -2.6..2.85 m)."""
    oak, iron = kit["Oak"], kit["Iron"]
    posts = [
        (0.0, 0.0, 2.85, 0.28, 0.08, 0.05),
        (0.54, -0.26, 2.28, 0.24, -0.11, 0.08),
        (-0.46, -0.34, 1.78, 0.23, 0.06, -0.12),
    ]
    for x, y, top_z, r, lx, ly in posts:
        tube(oak, [
            Vector((x, y, -2.60)),
            Vector((x + lx * 0.5, y + ly * 0.5, 0.40)),
            Vector((x + lx, y + ly, top_z)),
            Vector((x + lx * 1.08, y + ly * 1.08, top_z + 0.24)),
        ], [r * 1.12, r, r * 0.92, r * 0.42], sides=7)
    # Forged iron lashing collars binding the cluster above waterline
    for bz in (0.95, 1.48):
        turned(iron, 0.03, -0.18, [(bz - 0.09, 0.68), (bz + 0.09, 0.68)], n=8)


def build_bollard(kit: dict[str, Surface]) -> None:
    """Heavy cast-iron ship mooring bollard on octagonal quay stone drum (z = -2.0..1.38 m)."""
    stone, iron = kit["Stone"], kit["Iron"]
    turned(stone, 0.0, 0.0, [(-2.00, 0.88), (-0.10, 0.78), (0.42, 0.72), (0.50, 0.64)], n=8)
    turned(iron, 0.0, 0.0, [
        (0.46, 0.44), (0.58, 0.34), (1.06, 0.30),
        (1.16, 0.48), (1.30, 0.46), (1.38, 0.26),
    ], n=8)
    # Heavy iron mooring ring hanging on front flank
    ring = []
    for k in range(11):
        ang = tau * k / 10.0
        ring.append(Vector((0.22 * cos(ang), -0.36, 0.76 + 0.22 * sin(ang))))
    tube(iron, ring, [0.055] * len(ring), sides=5)


def build_sea_stack(kit: dict[str, Surface], rng) -> None:
    """Jagged columnar coastal basalt sea-stack monoliths rising from storm ocean (z = -6.5..20.5 m)."""
    stone = kit["Stone"]
    # Clustered asymmetric hexagonal/pentagonal basalt columns with fractured flat-sheared crowns & craggy spurs
    columns = [
        # (cx, cy, base_r, height, lean_x, lean_y, sides, shear_tilt)
        (0.0, 0.0, 3.1, 20.5, 1.8, -1.1, 6, 0.55),
        (-2.6, 1.4, 2.3, 14.8, -1.2, 0.8, 6, -0.48),
        (2.4, -1.6, 2.2, 11.4, 1.5, 0.9, 5, 0.62),
        (-1.2, -2.5, 1.9, 8.2, -0.6, -1.2, 6, -0.35),
        (1.8, 2.3, 1.8, 12.6, 0.9, 1.3, 5, 0.42),
        (-4.1, -0.8, 1.7, 6.4, -1.4, -0.4, 6, -0.50),
        (4.0, 0.6, 1.6, 5.2, 1.3, 0.5, 5, 0.40),
    ]
    for cx, cy, base_r, h, lean_x, lean_y, sides, shear in columns:
        radii = [rng.uniform(0.74, 1.26) for _ in range(sides)]
        twist = rng.uniform(0.0, tau)
        # Craggy stepped coastal basalt strata — steep vertical cliffs, wave-cut notch, fractured summit!
        levels = [
            (-6.5, 1.35),
            (-1.0, 1.08),
            (0.8, 0.90),    # Wave-eroded tidal undercut
            (4.2, 1.00),    # Steep overhanging basalt ledge
            (h * 0.58, 0.82),
            (h * 0.86, 0.54),
            (h, 0.24),      # Fractured broken rocky crown (not a smooth cone point!)
        ]
        rings = []
        for idx, (z, sc) in enumerate(levels):
            frac = max(0.0, (z + 6.5) / (h + 6.5))
            ox = cx + lean_x * frac * frac
            oy = cy + lean_y * frac * frac
            ring = []
            for k in range(sides):
                ang = twist + tau * k / sides
                r = base_r * radii[k] * sc
                # Diagonal rock cleavage plane across the sheared crown & mid ledges
                cleave = shear * r * cos(ang - twist) if idx >= 4 else 0.0
                dz = (rng.uniform(-0.35, 0.35) if 1 <= idx <= 5 else 0.0) + cleave
                ring.append((ox + r * cos(ang), oy + r * sin(ang), z + dz))
            rings.append(ring)
        sweep(stone, rings)


def castings(arena: Arena) -> dict[str, float]:
    parts: dict[str, dict[str, Surface]] = defaultdict(lambda: defaultdict(Surface))
    build_bastion(parts["Bastion"])
    build_wreck_hull(parts["WreckHull"])
    build_arch(parts["Arch"])
    build_brazier(parts["Brazier"])
    build_mortar_perch(parts["MortarPerch"])
    build_timber_piling(parts["TimberPiling"])
    build_bollard(parts["Bollard"])
    build_sea_stack(parts["SeaStack"], arena.rng)

    master_min_z: dict[str, float] = {}
    for group, surfaces in parts.items():
        min_z = float("inf")
        for mat_name, surface in surfaces.items():
            arena.mesh(f"{group}_{mat_name}", surface)
            for v in surface.vertices:
                min_z = min(min_z, v[2])
        master_min_z[group] = min_z
    return master_min_z


def install(arena: Arena):
    posts: dict[str, list[list[float]]] = defaultdict(list)
    mortar_perches: list[list[float]] = []

    def place(group: str, x: float, y: float, z: float = 0.0, turn: float = 0.0, scale: float = 1.0) -> None:
        posts[group].append(godot((x, y, z)) + [round(turn, 6), round(scale, 6)])

    # 1. Eight monumental corner & flanking sea-fort Bastions anchoring the octagonal perimeter
    bastion_sites = [
        (-19.2, -38.6, 0.35, 1.00), (19.2, -38.6, -0.35, 1.00),
        (-35.2, -24.4, 1.15, 1.08), (35.2, -24.4, -1.15, 1.08),
        (-35.2, 22.4, 1.95, 1.08), (35.2, 22.4, -1.95, 1.08),
        (-20.8, 38.6, 2.75, 1.05), (20.8, 38.6, -2.75, 1.05),
    ]
    for bx, by, turn, sc in bastion_sites:
        place("Bastion", bx, by, 0.0, turn, sc)

    # 2. Eight Sea-Gate & Breached Wave-Drainage Arches
    # Grand Entry Sea-Gate Arch & North Bastion Sea-Gate Arch
    place("Arch", 0.0, -37.8, floor_z(0.0, -37.5), 0.0, 1.32)
    place("Arch", 0.0, 37.8, floor_z(0.0, 37.5), 0.0, 1.44)
    # 6 Breached West & East Sea-Wall Drainage Arches aligned exactly with the 3 lateral wave lanes!
    for _lane_id, cy, hw in WAVE_LANES_BLENDER:
        arch_scale = 0.96 if hw > 5.0 else 0.88
        place("Arch", -34.2, cy, 0.0, -pi * 0.5, arch_scale)
        place("Arch", 34.2, cy, 0.0, pi * 0.5, arch_scale)

    # 3. Eight Cantilevered Wall-Bolted Mortar Perches (4 West, 4 East)
    # Each MortarPerch local origin (0,0) is dead-center under the turret swivel ring (z + 1.92),
    # with its front (+Y Blender / -Z Godot) facing inward and rear (-Y) embedded deep in seawall.
    # Godot yaw convention: rotation.y = atan2(-dx, -dz) where (dx, dz) = Godot inward vector.
    def add_mortar_perch(bx: float, by: float, in_bx: float, in_by: float) -> None:
        fz = floor_z(bx, by)
        # Convert Blender inward (in_bx, in_by) -> Godot (dx = in_bx, dz = -in_by)
        gx_in, gz_in = in_bx, -in_by
        yaw = atan2(-gx_in, -gz_in)
        place("MortarPerch", bx, by, fz, yaw, 1.0)
        # Store unscaled Godot coordinates [gx, gy, gz, yaw] directly atop the iron swivel ring!
        gx, gy, gz = godot((bx, by, fz + 1.92))
        mortar_perches.append([gx, gy, gz, round(yaw, 6)])

    # SW / SE chamfer inward normals: wall (-18,-38)->(-34,-24) has inward (+14, +16) normalized
    sw_n = Vector((14.0, 16.0)).normalized()
    nw_n = Vector((16.0, -14.0)).normalized()

    # Alternating W / E order so partial spawns still flank both walls symmetrically!
    add_mortar_perch(-33.1, -8.8, 1.0, 0.0)              # W South-Mid pier
    add_mortar_perch(33.1, -8.8, -1.0, 0.0)              # E South-Mid pier
    add_mortar_perch(-33.1, 8.5, 1.0, 0.0)               # W North-Mid pier
    add_mortar_perch(33.1, 8.5, -1.0, 0.0)               # E North-Mid pier
    add_mortar_perch(-26.8, -28.9, sw_n.x, sw_n.y)       # SW flank bastion
    add_mortar_perch(26.8, -28.9, -sw_n.x, sw_n.y)       # SE flank bastion
    add_mortar_perch(-26.7, 29.0, nw_n.x, nw_n.y)        # NW bastion flank
    add_mortar_perch(26.7, 29.0, -nw_n.x, nw_n.y)        # NE bastion flank

    # 4. Dramatic Wrecked Carrack Ship Hulls jammed into outer fort breakwaters & flanking reefs
    # Positioned solidly outside BoundaryWard so massive prows/masts frame BOTH flanks from Entry without blocking nav!
    place("WreckHull", -33.0, -31.5, -0.30, -0.78, 1.28)   # SW corner wreck looming over SW seawall
    place("WreckHull", 33.8, 28.4, -0.20, 2.32, 1.34)      # NE corner wreck framing North Bastion right
    place("WreckHull", -35.8, 26.8, -0.22, -2.25, 1.32)    # NW corner wreck framing North Bastion left
    place("WreckHull", -38.8, 11.2, -0.65, -1.22, 1.22)    # West breach outer reef shattered hull
    place("WreckHull", 39.2, -11.5, -0.60, 1.78, 1.24)     # East breach outer reef shattered hull

    # 5. Grounded Harbor Timber Pilings & Cast-Iron Mooring Bollards (seated deeply, clear of nav & markers!)
    piling_sites = [
        # Outer harbor approach & breakwater dolphin pilings
        (-13.5, -40.2, 0.0, 0.2, 1.15), (13.5, -40.2, 0.0, -0.4, 1.12),
        (-36.4, -10.5, -0.3, 0.8, 1.20), (36.4, -10.5, -0.3, -0.6, 1.18),
        (-36.4, 9.8, -0.3, 1.4, 1.22), (36.4, 9.8, -0.3, -1.2, 1.15),
        # Inner quay edge accents (strictly clear of Entry line, Reward 8m disc, Gates, & wave lanes!)
        (-15.6, -34.2, 0.34, 0.5, 0.92), (15.6, -34.2, 0.34, -0.5, 0.92),
        (-17.8, 34.4, 0.34, 1.1, 0.95), (17.8, 34.4, 0.34, -1.1, 0.95),
    ]
    for px, py, pz, turn, sc in piling_sites:
        place("TimberPiling", px, py, pz, turn, sc)

    bollard_sites = [
        (-11.5, -35.8, 0.34, 0.0, 1.0), (11.5, -35.8, 0.34, 0.0, 1.0),
        (-14.2, -29.8, 0.34, 0.25, 1.0), (14.2, -29.8, 0.34, -0.25, 1.0),
        (-13.8, 34.2, 0.34, pi, 1.0), (13.8, 34.2, 0.34, pi, 1.0),
        (-15.2, 27.6, 0.34, pi - 0.25, 1.0), (15.2, 27.6, 0.34, pi + 0.25, 1.0),
    ]
    for bx, by, bz, turn, sc in bollard_sites:
        place("Bollard", bx, by, bz, turn, sc)

    # 6. Sixteen Warm Harbor Fire-Cresset Braziers casting amber reflections over black tidewater
    brazier_sites = [
        # Entry Quay landing flanks (clear of x in [-7..7] Entry line)
        (-9.6, -33.2, 0.34, 0.0, 1.08), (9.6, -33.2, 0.34, 0.0, 1.08),
        (-12.2, -25.0, 0.08, 0.0, 1.00), (12.2, -25.0, 0.08, 0.0, 1.00),
        # Central Causeway Dais diagonal outer corners (d_oct = 13.6 > 12.5, 13.6 m clear of Reward!)
        (-9.8, -9.8, 0.0, 0.4, 1.12), (9.8, -9.8, 0.0, -0.4, 1.12),
        (-9.8, 9.8, 0.0, 2.7, 1.12), (9.8, 9.8, 0.0, -2.7, 1.12),
        # Seawall breach pier flanking beacons
        (-30.2, -10.8, 0.0, -pi * 0.5, 1.02), (30.2, -10.8, 0.0, pi * 0.5, 1.02),
        (-30.2, 10.2, 0.0, -pi * 0.5, 1.02), (30.2, 10.2, 0.0, pi * 0.5, 1.02),
        # North Gate Bastion flanks (well clear of Gate0/1/2 at x = -7, 0, +7, y = 29)
        (-13.2, 26.8, 0.34, 0.0, 1.06), (13.2, 26.8, 0.34, 0.0, 1.06),
        (-11.4, 34.8, 0.34, 0.0, 1.10), (11.4, 34.8, 0.34, 0.0, 1.10),
    ]
    for bx, by, bz, turn, sc in brazier_sites:
        place("Brazier", bx, by, bz, turn, sc)

    # 7. Coastal Basalt Sea-Stack reef clusters framing the surrounding roaring ocean skyline
    # Clustered naturally with dramatic open ocean gaps — especially open toward the NNW moonlit rift!
    cluster_bearings = [
        # (bearing_deg_from_north, dist_range, count, scale_range)
        (18.0, (66.0, 96.0), 4, (0.95, 1.65)),
        (56.0, (68.0, 108.0), 5, (0.85, 1.85)),
        (102.0, (70.0, 112.0), 4, (0.80, 1.60)),
        (148.0, (72.0, 116.0), 4, (0.85, 1.55)),
        (-152.0, (72.0, 114.0), 4, (0.80, 1.55)),
        (-106.0, (68.0, 108.0), 5, (0.90, 1.75)),
        (-68.0, (66.0, 98.0), 4, (0.85, 1.65)),
    ]
    for bearing_deg, (r_lo, r_hi), count, (s_lo, s_hi) in cluster_bearings:
        for _k in range(count):
            ang = (bearing_deg + arena.rng.uniform(-14.0, 14.0)) * pi / 180.0
            r = arena.rng.uniform(r_lo, r_hi)
            sx, sy = r * sin(ang), r * cos(ang)
            sc = arena.rng.uniform(s_lo, s_hi)
            place("SeaStack", sx, sy, -0.8, arena.rng.uniform(0.0, tau), sc)

    # Strategic Anchor-Brute stations (unscaled Godot coords; ArenaLayout._scale_metadata scales XZ!)
    stations = [
        godot((-16.0, -16.0, 0.0)),
        godot((16.0, -16.0, 0.0)),
        godot((-21.0, 0.0, 0.0)),
        godot((21.0, 0.0, 0.0)),
        godot((-15.0, 16.0, 0.0)),
        godot((15.0, 16.0, 0.0)),
    ]

    # Wave lanes in unscaled Godot coords (drowned_causeway.gd scales by XZ_SCALE).
    wave_lanes = [
        {"id": lane_id, "z": round(-cy, 6), "half_width": hw, "x_min": -34.0, "x_max": 34.0}
        for lane_id, cy, hw in WAVE_LANES_BLENDER
    ]

    return posts, mortar_perches, stations, wave_lanes


def validate_grounding(arena: Arena, placements: dict[str, list[list[float]]],
                       master_min_z: dict[str, float], mortar_perches: list[list[float]]) -> None:
    """Programmatically assert ZERO floating placements and clean marker/nav clearance."""
    total = 0
    for group, rows in placements.items():
        if group not in master_min_z:
            raise ValueError(f"Placement references unknown master group: {group}")
        min_z_local = master_min_z[group]
        for row in rows:
            gx, gy, gz, _yaw, scale = row
            bx, by, bz = gx, -gz, gy
            actual_base_z = bz + min_z_local * scale
            if inside((bx, by), OUTER_POLY):
                support_z = floor_z(bx, by)
            else:
                # Outer storm seabed / breakwater footing below outer ocean (-0.35 m)
                support_z = -0.35
            if actual_base_z > support_z + 0.05:
                raise ValueError(
                    f"FLOATING PLACEMENT detected: {group} at Blender ({bx:.2f}, {by:.2f}, {bz:.2f}) "
                    f"base_z={actual_base_z:.3f} > support_z={support_z:.3f} + 0.05"
                )
            total += 1

    # Verify every MortarPerch has a matching turret perch transform sitting flush on its deck
    perch_rows = placements["MortarPerch"]
    if len(perch_rows) != len(mortar_perches):
        raise ValueError("MortarPerch count mismatch with mortar_perches metadata")
    for p_row, mp in zip(perch_rows, mortar_perches):
        if abs(p_row[0] - mp[0]) > 1e-4 or abs(p_row[2] - mp[2]) > 1e-4:
            raise ValueError(f"Mortar perch XZ mismatch: {p_row} vs {mp}")
        if abs((p_row[1] + 1.92) - mp[1]) > 0.03:
            raise ValueError(f"Mortar perch Y not seated on deck: {p_row[1]} vs {mp[1]}")

    # Verify interior props stay clear of Reward 8m disc, Entry clear line, and Gates 3m clearance
    interior_prop_groups = ("Brazier", "Bollard", "TimberPiling", "MortarPerch")
    reward_xy = (0.0, 0.0)
    gate_xys = [(-7.0, 29.0), (0.0, 29.0), (7.0, 29.0)]
    for grp in interior_prop_groups:
        for gx, gy, gz, _yaw, _sc in placements.get(grp, []):
            bx, by = gx, -gz
            if hypot(bx - reward_xy[0], by - reward_xy[1]) < 8.5:
                raise ValueError(f"{grp} intrudes into Reward 8.5 m disc at ({bx}, {by})")
            if abs(by - (-32.0)) < 2.2 and abs(bx) < 8.0:
                raise ValueError(f"{grp} intrudes into Entry clear line at ({bx}, {by})")
            for gxy in gate_xys:
                if hypot(bx - gxy[0], by - gxy[1]) < 3.5:
                    raise ValueError(f"{grp} intrudes into Gate clearance at ({bx}, {by})")

    print(f"GROUNDING_OK: validated {total} placements (0 floating), {len(mortar_perches)} mortar perches.")


# ---------------------------------------------------------------------------
# Post-Export Blender Verification Renders (Cycles CPU with real PBR maps & sky)
# ---------------------------------------------------------------------------

def _make_rock_mat(name: str, uv_scale: float = 0.14, tint=(0.24, 0.30, 0.35, 1.0)):
    """Raw fractured coastal basalt rock material (no ashlar brick seams!) for outer SeaStacks."""
    tex_dir = ROOT / "assets/world/textures"
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = 0.72
    bsdf.inputs["Metallic"].default_value = 0.0

    tex_coord = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    links.new(tex_coord.outputs["Object"], mapping.inputs["Vector"])

    def load_box(fname: str, colorspace: str):
        img = bpy.data.images.load(str(tex_dir / fname), check_existing=True)
        img.colorspace_settings.name = colorspace
        n = nodes.new("ShaderNodeTexImage")
        n.image = img
        n.projection = "BOX"
        n.projection_blend = 0.25
        links.new(mapping.outputs["Vector"], n.inputs["Vector"])
        return n

    alb = load_box("granite.png", "sRGB")
    mix_col = nodes.new("ShaderNodeMix")
    mix_col.data_type = "RGBA"
    mix_col.blend_type = "MULTIPLY"
    mix_col.inputs["Factor"].default_value = 1.0
    mix_col.inputs[7].default_value = tint
    links.new(alb.outputs["Color"], mix_col.inputs[6])
    links.new(mix_col.outputs[2], bsdf.inputs["Base Color"])

    nrm = load_box("granite_n.png", "Non-Color")
    nrm_map = nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = 1.15
    links.new(nrm.outputs["Color"], nrm_map.inputs["Color"])
    links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def _make_pbr_mat(name: str, stem: str, uv_scale: float = 0.25,
                  tint=(1.0, 1.0, 1.0, 1.0), metallic_mult: float = 0.0,
                  rough_mult: float = 1.0, world_box: bool = False):
    tex_dir = ROOT / "assets/world/drowned_causeway"
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = nodes.get("Principled BSDF")

    tex_coord = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    if world_box:
        links.new(tex_coord.outputs["Object"], mapping.inputs["Vector"])
    else:
        links.new(tex_coord.outputs["UV"], mapping.inputs["Vector"])

    def load_tex(fname: str, colorspace: str):
        img = bpy.data.images.load(str(tex_dir / fname), check_existing=True)
        img.colorspace_settings.name = colorspace
        n = nodes.new("ShaderNodeTexImage")
        n.image = img
        if world_box:
            n.projection = "BOX"
            n.projection_blend = 0.2
        links.new(mapping.outputs["Vector"], n.inputs["Vector"])
        return n

    alb_node = load_tex(f"{stem}_albedo.png", "sRGB")
    mix_col = nodes.new("ShaderNodeMix")
    mix_col.data_type = "RGBA"
    mix_col.blend_type = "MULTIPLY"
    mix_col.inputs["Factor"].default_value = 1.0
    mix_col.inputs[7].default_value = tint
    links.new(alb_node.outputs["Color"], mix_col.inputs[6])
    links.new(mix_col.outputs[2], bsdf.inputs["Base Color"])

    orm_node = load_tex(f"{stem}_orm.png", "Non-Color")
    sep = nodes.new("ShaderNodeSeparateColor")
    links.new(orm_node.outputs["Color"], sep.inputs["Color"])

    if rough_mult != 1.0:
        rmul = nodes.new("ShaderNodeMath")
        rmul.operation = "MULTIPLY"
        rmul.inputs[1].default_value = rough_mult
        links.new(sep.outputs["Green"], rmul.inputs[0])
        links.new(rmul.outputs["Value"], bsdf.inputs["Roughness"])
    else:
        links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])

    if metallic_mult > 0.0:
        mmul = nodes.new("ShaderNodeMath")
        mmul.operation = "MULTIPLY"
        mmul.inputs[1].default_value = metallic_mult
        links.new(sep.outputs["Blue"], mmul.inputs[0])
        links.new(mmul.outputs["Value"], bsdf.inputs["Metallic"])
    else:
        bsdf.inputs["Metallic"].default_value = 0.0

    nrm_node = load_tex(f"{stem}_normal.png", "Non-Color")
    nrm_map = nodes.new("ShaderNodeNormalMap")
    nrm_map.inputs["Strength"].default_value = 0.9
    links.new(nrm_node.outputs["Color"], nrm_map.inputs["Color"])
    links.new(nrm_map.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def render_previews(placements: dict[str, list[list[float]]]) -> None:
    """Assemble the Godot-scaled instanced arena in Blender and render 3 verification PNGs."""
    out_dir = ROOT / ".runtime/drowned_causeway_arena"
    out_dir.mkdir(parents=True, exist_ok=True)

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 28
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = 0.35

    # Paint storm sky panorama into Blender World
    world = bpy.data.worlds.new("DrownedSky")
    scene.world = world
    wn, wl = world.node_tree.nodes, world.node_tree.links
    wn.clear()
    bg = wn.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 1.35
    out_w = wn.new("ShaderNodeOutputWorld")
    env = wn.new("ShaderNodeTexEnvironment")
    sky_img = bpy.data.images.load(str(ROOT / "assets/world/skies/drowned_causeway.png"), check_existing=True)
    env.image = sky_img
    wl.new(env.outputs["Color"], bg.inputs["Color"])
    wl.new(bg.outputs["Background"], out_w.inputs["Surface"])

    # Materials using our generated 1024x1024 PBR maps
    mat_floor = _make_pbr_mat("PreviewFloor", "flagstone", uv_scale=0.18,
                              tint=(0.56, 0.62, 0.68, 1.0), rough_mult=0.35, world_box=True)
    mat_stone = _make_pbr_mat("PreviewStone", "seawall", uv_scale=0.22,
                              tint=(0.74, 0.78, 0.82, 1.0), world_box=True)
    mat_stack = _make_rock_mat("PreviewStack", uv_scale=0.12, tint=(0.24, 0.30, 0.36, 1.0))
    mat_oak = _make_pbr_mat("PreviewOak", "hull_oak", uv_scale=0.45,
                            tint=(0.82, 0.76, 0.70, 1.0), metallic_mult=1.0)
    mat_iron = _make_pbr_mat("PreviewIron", "iron", uv_scale=0.65,
                             tint=(0.85, 0.88, 0.90, 1.0), metallic_mult=1.0)
    mat_coals = bpy.data.materials.new("PreviewCoals")
    bsdf_c = mat_coals.node_tree.nodes.get("Principled BSDF")
    bsdf_c.inputs["Base Color"].default_value = (0.35, 0.08, 0.02, 1.0)
    bsdf_c.inputs["Emission Color"].default_value = (1.0, 0.42, 0.08, 1.0)
    bsdf_c.inputs["Emission Strength"].default_value = 18.0

    mat_map = {
        "Stone": mat_stone,
        "Oak": mat_oak,
        "Iron": mat_iron,
        "Coals": mat_coals,
        "SeaStack_Stone": mat_stack,
    }

    # Scale world meshes by XZ_SCALE, hide BoundaryWard & master templates
    masters: dict[str, list[tuple[str, bpy.types.Mesh]]] = defaultdict(list)
    for obj in list(scene.objects):
        if obj.type != "MESH":
            continue
        if obj.name == "FloorCauseway":
            obj.scale = (XZ_SCALE, XZ_SCALE, 1.0)
            obj.data.materials.clear()
            obj.data.materials.append(mat_floor)
        elif obj.name == "SeaSkirt":
            obj.scale = (XZ_SCALE, XZ_SCALE, 1.0)
            obj.data.materials.clear()
            obj.data.materials.append(mat_stone)
        elif obj.name == "BoundaryWard":
            obj.hide_render = True
            obj.hide_viewport = True
        elif "_" in obj.name:
            grp = obj.name.split("_", 1)[0]
            masters[grp].append((obj.name, obj.data))
            obj.hide_render = True
            obj.hide_viewport = True

    # Instantiate every placement at exact Godot-scaled Blender world coordinates!
    for group, rows in placements.items():
        span_s = XZ_SCALE if group in SPAN_GROUPS else 1.0
        for idx, (gx, gy, gz, yaw, sc) in enumerate(rows):
            bx, by, bz = gx * XZ_SCALE, -gz * XZ_SCALE, gy
            for full_name, mesh_data in masters.get(group, []):
                finish = full_name.split("_", 1)[1]
                inst = bpy.data.objects.new(f"Inst_{full_name}_{idx}", mesh_data)
                inst.location = (bx, by, bz)
                inst.rotation_euler = (0.0, 0.0, yaw)
                inst.scale = (span_s * sc, span_s * sc, sc)
                scene.collection.objects.link(inst)
                if not mesh_data.materials or mesh_data.materials[0].name != mat_map.get(full_name, mat_map[finish]).name:
                    mesh_data.materials.clear()
                    mesh_data.materials.append(mat_map.get(full_name, mat_map[finish]))

            # Add warm glowing harbor brazier lights & flame proxy cones
            if group == "Brazier":
                ldata = bpy.data.lights.new(f"BrazierLight_{idx}", type="POINT")
                ldata.energy = 14000.0
                ldata.color = (1.0, 0.52, 0.18)
                ldata.shadow_soft_size = 0.75
                lobj = bpy.data.objects.new(f"BrazierLight_{idx}", ldata)
                lobj.location = (bx, by, bz + 2.25 * sc)
                scene.collection.objects.link(lobj)

    # Glossy dark black tidewater plane (z = WATER_Y) clipped to fort octagon + outer storm ocean (z = -0.35)
    mat_water = bpy.data.materials.new("PreviewTidewater")
    wn2, wl2 = mat_water.node_tree.nodes, mat_water.node_tree.links
    bsdf_w = wn2.get("Principled BSDF")
    bsdf_w.inputs["Base Color"].default_value = (0.012, 0.028, 0.042, 1.0)
    bsdf_w.inputs["Roughness"].default_value = 0.06
    bsdf_w.inputs["IOR"].default_value = 1.333
    bsdf_w.inputs["Alpha"].default_value = 0.82
    noise_w = wn2.new("ShaderNodeTexNoise")
    noise_w.inputs["Scale"].default_value = 0.32
    noise_w.inputs["Detail"].default_value = 6.0
    bump_w = wn2.new("ShaderNodeBump")
    bump_w.inputs["Strength"].default_value = 0.14
    wl2.new(noise_w.outputs["Fac"], bump_w.inputs["Height"])
    wl2.new(bump_w.outputs["Normal"], bsdf_w.inputs["Normal"])

    # Inner octagonal tidewater mesh
    w_surf = Surface()
    w_rim = [(x * XZ_SCALE * 1.015, y * XZ_SCALE * 1.015, WATER_Y) for x, y in OUTER_POLY]
    for i in range(len(w_rim)):
        w_surf.triangle((0.0, 0.0, WATER_Y), w_rim[i], w_rim[(i + 1) % len(w_rim)])
    w_mesh = bpy.data.meshes.new("PreviewTidewaterMesh")
    w_mesh.from_pydata(w_surf.vertices, [], w_surf.faces)
    w_mesh.materials.append(mat_water)
    w_obj = bpy.data.objects.new("PreviewTidewater", w_mesh)
    scene.collection.objects.link(w_obj)

    # Outer storm ocean (expansive horizon ocean plane so no rectangular ocean border appears in overview)
    bpy.ops.mesh.primitive_plane_add(size=1400.0, location=(0.0, 0.0, -0.35))
    ocean = bpy.context.active_object
    ocean.name = "PreviewOcean"
    ocean.data.materials.append(mat_water)

    # Cool silver-blue storm moonlight Sun matching sky rift
    sun_data = bpy.data.lights.new("StormMoon", type="SUN")
    sun_data.energy = 2.6
    sun_data.color = (0.68, 0.82, 0.94)
    sun_obj = bpy.data.objects.new("StormMoon", sun_data)
    # Shine from NNW (-X, +Y, +Z) across the fort toward Entry
    sun_dir = Vector((0.43, -0.81, -0.41)).normalized()
    sun_obj.rotation_euler = sun_dir.to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(sun_obj)

    # Camera helper
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 28.0
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    shots = [
        ("overview.png", Vector((-46.0, -108.0, 62.0)), Vector((0.0, 6.0, 1.5)), 26.0),
        ("eye_level.png", Vector((0.0, -56.5, 4.4)), Vector((0.0, 16.0, 2.2)), 26.0),
        ("wreck_detail.png", Vector((-30.0, -24.0, 9.5)), Vector((-56.0, -48.0, 2.5)), 30.0),
    ]
    for filename, pos, target, lens in shots:
        cam_data.lens = lens
        cam_obj.location = pos
        cam_obj.rotation_euler = (target - pos).normalized().to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(out_dir / filename)
        bpy.ops.render.render(write_still=True)
        print(f"RENDER_OK: {out_dir / filename}")


def main() -> None:
    arena = Arena("drowned_causeway", 84206)
    plan(arena)
    master_min_z = castings(arena)
    placements, mortar_perches, stations, wave_lanes = install(arena)
    validate_grounding(arena, placements, master_min_z, mortar_perches)

    layout = {
        "footprint": "Flooded octagonal sea-fort courtyard, dry Entry Quay, raised awash central Reward dais, North Gate Bastion, 3 wave breaches, 8 wall mortar perches",
        "water_y": WATER_Y,
        "placements": placements,
        "stations": stations,
        "wave_lanes": wave_lanes,
        "mortar_perches": mortar_perches,
    }
    arena.finish(
        layout,
        sources=[Path(__file__).with_name("arena_mesh.py"), Path(__file__)],
        cave_variant=False,
    )
    render_previews(placements)


if __name__ == "__main__":
    main()
