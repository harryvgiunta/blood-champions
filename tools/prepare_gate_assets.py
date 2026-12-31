"""Author the run's five gates: real doorways, not boxes with flat colours.

A gate used to be a stack of `Geo.box` primitives under a `StandardMaterial3D`
colour - a grey post, a black post, a red post. These are the doors themselves:
coursed granite for the wood's own gate, black basalt hung with bone for the
devils', a body turned inside out for the clones', barnacle-crusted sea-fort
stone and ship timber for the Drowned Causeway, and faceted sapphire glacial
ice erupting from frosted slate for the Pale Gorge. Each is built here as
geometry and baked in Cycles into per-material PBR, through the same bake the
chests use (`tools/pbr_bake.py`).

Ten materials, one atlas each:

    Gate_Granite       2048  ashlar courses, chisel marks, moss in the crevices
    Gate_Basalt        1024  the devils' rock: near-black, broken, porous
    Gate_Bone          1024  crania, ribs, talons - pitted, not polished
    Gate_Flesh         1024  the clones' columns, sinew and heart
    Gate_Iron          1024  straps, sockets, spikes and hooks
    Gate_Seastone      1024  rain-slick sea-fort granite, calcified barnacles, verdigris
    Gate_Driftwood     1024  waterlogged ship-oak timber lintel and knees
    Gate_Seairon       1024  salt-corroded iron bands, anchor chains, storm-lantern cages
    Gate_GlacierSlate  1024  frosted dark basalt-slate bedrock footings
    Gate_GlacierIce    1024  faceted sapphire glacial ice pillars, icicles and frost runes

The glowing sheet is NOT here: its colour is the biome's promise, so the runtime
lays it in the opening and owns the lamp (`scripts/roguelite/gate_visual.gd`).

Footprint matches the primitive gate it replaces, so interaction framing, gate
spacing and the plaques above it do not move: posts on x = +-1.30, lintel at
3.4 m, an opening 2.2 m wide and 2.9 m tall.

    python tools/build_gate_assets.py
"""

from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pbr_bake as pbr  # noqa: E402
import prepare_cave_kit as cave  # noqa: E402
import prop_primitives as prop  # noqa: E402
from prop_primitives import add_cube, add_cylinder, add_shell, add_sphere, add_torus  # noqa: E402

SEED = 9021
TEX = {
    "granite": 2048, "basalt": 1024, "bone": 1024, "flesh": 1024, "iron": 1024,
    "seastone": 1024, "driftwood": 1024, "seairon": 1024,
    "glacier_slate": 1024, "glacier_ice": 1024,
}
METALLIC = {
    "granite": 0.0, "basalt": 0.0, "bone": 0.0, "flesh": 0.0, "iron": 0.55,
    "seastone": 0.0, "driftwood": 0.0, "seairon": 0.62,
    "glacier_slate": 0.0, "glacier_ice": 0.0,
}
# Existing atlases keep their exact UV cells; new biome materials each own a full 1024 atlas.
CELLS = {
    "granite": {"watchers": (0.0, 0.0, 1.0, 1.0)},
    "basalt": {"demons": (0.0, 0.0, 1.0, 1.0)},
    "bone": {"demons": (0.0, 0.0, 0.5, 1.0), "clones": (0.5, 0.0, 1.0, 1.0)},
    "flesh": {"clones": (0.0, 0.0, 1.0, 1.0)},
    "iron": {"watchers": (0.0, 0.0, 0.5, 0.5), "demons": (0.5, 0.0, 1.0, 0.5),
        "clones": (0.0, 0.5, 0.5, 1.0)},
    "seastone": {"causeway": (0.0, 0.0, 1.0, 1.0)},
    "driftwood": {"causeway": (0.0, 0.0, 1.0, 1.0)},
    "seairon": {"causeway": (0.0, 0.0, 1.0, 1.0)},
    "glacier_slate": {"glacier": (0.0, 0.0, 1.0, 1.0)},
    "glacier_ice": {"glacier": (0.0, 0.0, 1.0, 1.0)},
}
SPACING = 5.0

VARIANTS = [
    {"id": "watchers", "node": "Gate_Watchers", "groups": ("granite", "iron")},
    {"id": "demons", "node": "Gate_Demons", "groups": ("basalt", "bone", "iron")},
    {"id": "clones", "node": "Gate_Clones", "groups": ("flesh", "bone", "iron")},
    {"id": "causeway", "node": "Gate_Causeway", "groups": ("seastone", "driftwood", "seairon")},
    {"id": "glacier", "node": "Gate_Glacier", "groups": ("glacier_slate", "glacier_ice")},
]

POST_X = 1.30
POST_W = 0.60
POST_D = 0.62
LINTEL_Z = 3.40


def log(*parts) -> None:
    print("gates:", *parts, flush=True)


def _args() -> tuple[Path, Path]:
    argv = sys.argv
    if "--" not in argv or len(argv) - argv.index("--") < 2:
        raise SystemExit("usage: blender -b --python tools/prepare_gate_assets.py"
            " -- <out_dir> [<work_dir>]")
    rest = argv[argv.index("--") + 1:]
    root = Path(__file__).resolve().parent.parent
    work = Path(rest[1]) if len(rest) > 1 else root / ".runtime" / "gate-build"
    return Path(rest[0]).resolve(), work.resolve()


# --- shapes the doors need --------------------------------------------------


def rough_prism(bm, centre, radius: float, height: float, sides: int, salt: float,
        taper: float = 1.0):
    """A broken column segment: a low-sided cylinder whose every ring is pushed
    in and out by a seeded field, so the silhouette is rock and not a tube."""
    res = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=sides,
        radius1=radius, radius2=radius * taper, depth=height)
    verts = res["verts"]
    for vert in verts:
        jitter = cave.fbm(vert.co.x * 3.1 + salt, vert.co.y * 3.1, vert.co.z * 3.1, 3)
        vert.co.x += (jitter - 0.5) * radius * 0.85
        vert.co.y += (jitter - 0.5) * radius * 0.85
    bmesh.ops.translate(bm, vec=Vector(centre), verts=verts)
    return verts


def swept_column(bm, z0: float, z1: float, centre_x: float, centre_y: float,
        radius: float, rings: int = 12, sides: int = 14, twist: float = 0.0,
        salt: float = 0.0, flare: float = 0.0):
    """A column swept from rings whose radius swells with a noise field: the
    clones' posts are muscle, so the surface has to be irregular everywhere."""
    rows = []
    for row in range(rings + 1):
        t = row / rings
        z = z0 + (z1 - z0) * t
        ring = []
        for side in range(sides):
            angle = math.tau * side / sides + twist * t
            swell = 1.0 + flare * t
            wobble = 0.82 + 0.36 * cave.fbm(
                math.cos(angle) * 2.0 + salt, math.sin(angle) * 2.0, z * 1.7, 3)
            r = radius * swell * wobble
            ring.append(bm.verts.new((centre_x + math.cos(angle) * r,
                centre_y + math.sin(angle) * r, z)))
        rows.append(ring)
    for row in range(rings):
        for side in range(sides):
            nxt = (side + 1) % sides
            bm.faces.new((rows[row][side], rows[row][nxt], rows[row + 1][nxt],
                rows[row + 1][side]))
    bm.faces.new(rows[0][::-1])
    bm.faces.new(rows[-1])
    return rows


def arc_tube(bm, centre, radius: float, thickness: float, t0: float, t1: float,
        plane: str = "YZ", samples: int = 10, sides: int = 6):
    """A curved bone: a tube swept along an arc, for ribs and talons."""
    path = []
    for step in range(samples + 1):
        t = t0 + (t1 - t0) * step / samples
        if plane == "YZ":
            path.append(Vector((centre[0], centre[1] + math.cos(t) * radius,
                centre[2] + math.sin(t) * radius)))
        else:
            path.append(Vector((centre[0] + math.cos(t) * radius, centre[1],
                centre[2] + math.sin(t) * radius)))
    rings = []
    for index, point in enumerate(path):
        forward = (path[min(index + 1, len(path) - 1)] - path[max(index - 1, 0)])
        forward = forward.normalized() if forward.length > 1e-6 else Vector((0, 1, 0))
        side = forward.cross(Vector((1, 0, 0)))
        if side.length < 1e-6:
            side = Vector((0, 0, 1))
        side.normalize()
        up = forward.cross(side).normalized()
        ring = []
        for k in range(sides):
            angle = math.tau * k / sides
            offset = side * (math.cos(angle) * thickness) + up * (math.sin(angle) * thickness)
            ring.append(bm.verts.new(point + offset))
        rings.append(ring)
    for index in range(len(rings) - 1):
        for k in range(sides):
            nxt = (k + 1) % sides
            bm.faces.new((rings[index][k], rings[index][nxt], rings[index + 1][nxt],
                rings[index + 1][k]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    return rings


## Where the devils' skulls hang: three a post, at these heights.
SKULL_ROWS = (1.15, 2.05, 2.92)


def skull_at(side: int, row: int):
    """One skull's centre and size. Bones and iron bake into different atlases,
    so the sockets are derived from this rather than carried across builds."""
    return (side * POST_X, -0.34, SKULL_ROWS[row]), 0.17 + 0.01 * row


def skull_sockets() -> list:
    """Two iron stones a skull, set proud of the bone so they catch no light."""
    out = []
    for side in (-1, 1):
        for row in range(len(SKULL_ROWS)):
            centre, size = skull_at(side, row)
            for eye in (-1, 1):
                out.append(((centre[0] + eye * size * 0.40,
                    centre[1] - size * 0.86, centre[2] + size * 0.10), size * 0.31))
    return out


def rib_ring(bm, centre, major: float, minor: float, high: bool):
    """A bone band round a column: far more legible than an arc hanging in the
    air, and it reads as a ribcage binding a body at any distance."""
    add_torus(bm, centre, major, minor, "Z", 26 if high else 18, 8 if high else 6)


def skull(bm, centre, size: float):
    """A cranium with its jaw and a heavy brow. The lightless eyes are iron and
    go in that mesh."""
    add_sphere(bm, centre, size, 14, 10, (1.0, 0.95, 0.88))
    add_cube(bm, (centre[0], centre[1] + size * 0.10, centre[2] - size * 0.92),
        (size * 1.05, size * 0.72, size * 0.42), size * 0.10, 2)
    add_cube(bm, (centre[0], centre[1] - size * 0.66, centre[2] + size * 0.42),
        (size * 1.16, size * 0.34, size * 0.30), size * 0.08, 2)


# --- the three doors --------------------------------------------------------


def build_granite(variant: str, bm, high: bool):
    """Coursed ashlar: three blocks a post, a heavy lintel on corbels, a proud
    keystone. Each course is turned a degree or two off the last, so the wall
    reads as laid stone rather than an extruded rectangle."""
    block = 0.46 if not high else 0.48
    for side in (-1, 1):
        x = side * POST_X
        add_cube(bm, (x, 0.0, 0.08), (POST_W + 0.12, POST_D + 0.12, 0.16), 0.018, 3)
        z = 0.16
        for index, height in enumerate((1.02, 1.06, 0.98)):
            tilt = math.radians(0.9 * (1 if index % 2 else -1))
            centre = (x + 0.005 * (index - 1), 0.0, z + height * 0.5)
            # Turn the course before it is bevelled: a bevel replaces the corner
            # vertices, so a handle taken before it is stale afterwards.
            verts = add_cube(bm, centre, (block, POST_D + 0.02, height), 0.0, 2)
            bmesh.ops.rotate(bm, cent=centre, matrix=Matrix.Rotation(tilt, 4, "Y"),
                verts=verts)
            prop.bevel_verts(bm, verts, 0.020, 3)
            z += height
        # A raised pilaster down the outward face: the carved band.
        add_cube(bm, (x + side * (POST_W * 0.5 + 0.004), 0.0, 1.6),
            (0.05, 0.20, 2.6), 0.010, 2)
    # Corbels, then the lintel and its keystone.
    for side in (-1, 1):
        add_cube(bm, (side * POST_X, 0.0, 3.24), (0.34, POST_D + 0.04, 0.14), 0.012, 2)
    add_cube(bm, (0.0, 0.0, LINTEL_Z), (3.20, POST_D + 0.06, 0.52), 0.022, 3)
    # The keystone drops below the beam, where an arch's key would be.
    add_cube(bm, (0.0, -0.02, LINTEL_Z - 0.36), (0.40, POST_D + 0.02, 0.28), 0.016, 3)
    add_cylinder(bm, (0.0, -0.34, LINTEL_Z - 0.02), 0.10, 0.04, 16, "Y", 0.006)
    return bm


def build_basalt(variant: str, bm, high: bool):
    """The devils' rock: their gate is a break in the stone, so the posts are
    stacks of broken prisms of different widths and the lintel is a slab with
    teeth hanging off its underside."""
    sides = 7 if high else 5
    for side in (-1, 1):
        x = side * POST_X
        add_cube(bm, (x, 0.0, 0.10), (POST_W + 0.20, POST_D + 0.20, 0.20), 0.026, 3)
        z = 0.20
        for index, (height, radius) in enumerate(((0.86, 0.30), (0.94, 0.27),
                (0.86, 0.25), (0.50, 0.22))):
            rough_prism(bm, (x + 0.02 * (index - 1), 0.0, z + height * 0.5),
                radius, height, sides, salt=index * 3.7 + side, taper=0.92)
            z += height
    add_cube(bm, (0.0, 0.0, LINTEL_Z), (3.28, POST_D + 0.10, 0.54), 0.026, 3)
    # Teeth: a row of downward cones under the lintel.
    for step in range(7):
        x = -1.20 + 0.40 * step
        add_cylinder(bm, (x, -0.10, LINTEL_Z - 0.34), 0.075, 0.20, 6, "Z", 0.004, 0.05)
    return bm


def build_flesh(variant: str, bm, high: bool):
    """A body turned inside out: two columns of muscle, a mass across the top,
    and a heart hanging off it with its veins running back into the lintel."""
    for side in (-1, 1):
        swept_column(bm, 0.0, 3.30, side * POST_X, 0.0, 0.26, 16 if high else 10,
            16 if high else 11, twist=side * 0.6, salt=side * 2.0, flare=0.18)
        add_sphere(bm, (side * POST_X, 0.0, 0.06), 0.30, 12, 8, (1.0, 1.0, 0.55))
    # The lintel: a slab of the same flesh, lumped so it reads as tissue laid
    # across the two columns rather than as a beam.
    add_cube(bm, (0.0, 0.0, LINTEL_Z), (3.10, POST_D * 0.86, 0.36), 0.03, 3)
    for step in range(6):
        add_sphere(bm, (-1.35 + 0.54 * step, 0.0, LINTEL_Z + 0.02), 0.30, 14, 10,
            (1.0, 0.94, 0.88))
    # The heart, and two veins up into the mass.
    add_sphere(bm, (0.0, -0.30, LINTEL_Z - 0.44), 0.26, 14, 10, (1.0, 1.12, 0.92))
    add_sphere(bm, (0.17, -0.30, LINTEL_Z - 0.26), 0.16, 12, 8)
    add_sphere(bm, (-0.16, -0.30, LINTEL_Z - 0.28), 0.14, 12, 8)
    for side in (-1, 1):
        arc_tube(bm, (side * 0.14, -0.28, LINTEL_Z - 0.66), 0.26, 0.035,
            -math.pi * 0.15, math.pi * 0.55, "YZ", 6 if high else 4, 6)
    return bm


def build_bone(variant: str, bm, high: bool):
    if variant == "demons":
        for side in (-1, 1):
            for row in range(len(SKULL_ROWS)):
                centre, size = skull_at(side, row)
                skull(bm, centre, size)
            # Talons: three bone spikes off the top of each post.
            for step in range(3):
                arc_tube(bm, (side * POST_X, 0.06, 3.05), 0.34, 0.045,
                    math.pi * (0.05 + 0.22 * step), math.pi * (0.45 + 0.16 * step),
                    "XZ", 5 if high else 3, 6)
        # Ribs caught between the posts.
        for step in range(7):
            x = -1.05 + 0.35 * step
            arc_tube(bm, (x, 0.10, LINTEL_Z - 0.12), 0.30, 0.038,
                math.pi * 0.15, math.pi * 0.92, "YZ", 7 if high else 5, 6)
    else:
        # The clones' ribcage: a bone band round each column, and a sternum down
        # the front of it.
        for side in (-1, 1):
            x = side * POST_X
            for step in range(6):
                z = 0.52 + 0.50 * step
                rib_ring(bm, (x, 0.0, z), 0.305 + 0.006 * (step % 2), 0.034, high)
            add_cylinder(bm, (x, -0.30, 1.72), 0.042, 2.5, 8, "Z", 0.006, 0.9)
    return bm


def build_iron(variant: str, bm, high: bool):
    """Straps, sockets, spikes and hooks: the fittings every one of the three
    doors has some of."""
    if variant == "watchers":
        for side in (-1, 1):
            x = side * POST_X
            add_cube(bm, (x, 0.0, 3.14), (POST_W + 0.08, POST_D + 0.08, 0.07), 0.012, 2)
            add_cube(bm, (x, 0.0, 0.17), (POST_W + 0.09, POST_D + 0.09, 0.06), 0.010, 2)
            for step in range(4):
                add_sphere(bm, (x, -POST_D * 0.5 - 0.01, 0.40 + 0.62 * step),
                    0.022, 8, 6, (1.0, 1.0, 0.7))
        for side in (-1, 1):
            add_cube(bm, (side * 0.80, 0.0, LINTEL_Z), (0.10, POST_D + 0.10, 0.52),
                0.010, 2)
    elif variant == "demons":
        for side in (-1, 1):
            x = side * POST_X
            for step in range(2):
                add_cube(bm, (x, 0.0, 0.95 + 1.28 * step),
                    (POST_W + 0.12, POST_D + 0.12, 0.09), 0.014, 2)
            for step in range(3):
                add_cylinder(bm, (x - 0.10 + 0.10 * step, 0.16, 3.02 + 0.10 * step),
                    0.035, 0.42, 6, "Z", 0.004, 0.0)
        for step in range(4):
            add_sphere(bm, (-1.05 + 0.70 * step, -0.02, LINTEL_Z + 0.30), 0.06, 8, 6)
        for centre, radius in skull_sockets():
            add_sphere(bm, centre, radius, 8, 6, (1.0, 1.0, 0.6))
    else:
        for side in (-1, 1):
            x = side * POST_X
            for step in range(2):
                add_torus(bm, (x + 0.28 * -side, -0.22, 1.20 + 1.10 * step), 0.10, 0.022,
                    "X", 20 if high else 14, 6)
            add_cube(bm, (x, 0.0, 0.16), (0.42, POST_D + 0.06, 0.07), 0.010, 2)
        # The heart is held in a ring of iron.
        add_torus(bm, (0.0, -0.30, LINTEL_Z - 0.44), 0.34, 0.026, "Y", 26 if high else 18, 6)
    return bm


def _basis_from_dir(direction: Vector):
    """Build an orthonormal (u, v, w) frame with w along direction."""
    w = direction.normalized()
    ref = Vector((0.0, 0.0, 1.0)) if abs(w.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    u = ref.cross(w).normalized()
    v = w.cross(u).normalized()
    return u, v, w


def add_barnacle(bm, center, outward, radius: float, height: float, salt: float, high: bool):
    """A porous conical sea-barnacle shell with a recessed volcano crater."""
    u, v, w = _basis_from_dir(Vector(outward))
    origin = Vector(center)
    segs = 7 if high else 5
    # Closed loft: base skirt -> fluted cone -> crater lip -> recessed pore floor
    profile = (
        (-height * 0.22, radius * 1.05),
        (height * 0.52, radius * 0.78),
        (height * 1.00, radius * 0.45),
        (height * 0.40, radius * 0.17),
    )
    rows = []
    for ring_idx, (h, r) in enumerate(profile):
        row = []
        for s in range(segs):
            a = math.tau * s / segs + salt
            flute = 1.0 + (0.14 if ring_idx in (1, 2) else 0.04) * math.sin(a * 5.0 + salt * 3.0)
            rr = r * flute
            pt = origin + w * h + (u * math.cos(a) + v * math.sin(a)) * rr
            row.append(bm.verts.new(pt))
        rows.append(row)
    for i in range(len(rows) - 1):
        for s in range(segs):
            nxt = (s + 1) % segs
            bm.faces.new((rows[i][s], rows[i][nxt], rows[i + 1][nxt], rows[i + 1][s]))
    bm.faces.new(rows[0][::-1])
    bm.faces.new(rows[-1])


def barnacle_cluster(bm, origin, outward, spread: float, count: int, seed_offset: int, high: bool):
    """A dense cluster of differently sized barnacles clinging to coastal masonry."""
    rng = np.random.default_rng(SEED + seed_offset)
    u, v, w = _basis_from_dir(Vector(outward))
    base = Vector(origin)
    for idx in range(count):
        ang = rng.uniform(0.0, math.tau)
        dist = (0.0 if idx == 0 else rng.uniform(0.22, 1.0) * spread)
        pos = base + (u * math.cos(ang) + v * math.sin(ang)) * dist - w * 0.006
        r = rng.uniform(0.036, 0.068) * (1.18 if idx == 0 else 0.92)
        h = r * rng.uniform(0.75, 1.25)
        tilt = (w + (u * rng.uniform(-0.22, 0.22) + v * rng.uniform(-0.22, 0.22))).normalized()
        add_barnacle(bm, pos, tilt, r, h, float(rng.uniform(0.0, math.tau)), high)


def add_chain_link(bm, center, tangent, flip: bool, length: float, width: float,
        wire: float, high: bool):
    """One forged oval anchor-chain link oriented along tangent."""
    u, v, w = _basis_from_dir(Vector(tangent))
    plane_n = u if flip else v
    plane_b = v if flip else -u
    major_seg = 12 if high else 8
    minor_seg = 6 if high else 4
    orig = Vector(center)
    rx = length * 0.5
    ry = width * 0.5
    # Stadium-like oval curve in the (w, plane_b) plane
    pts = []
    for i in range(major_seg):
        a = math.tau * i / major_seg
        ca, sa = math.cos(a), math.sin(a)
        # Flatten the long sides slightly for authentic forged anchor links
        ex = math.copysign(abs(ca) ** 0.82, ca) * rx
        ey = math.copysign(abs(sa) ** 0.92, sa) * ry
        pts.append(orig + w * ex + plane_b * ey)
    rings = []
    for i, p in enumerate(pts):
        nxt = pts[(i + 1) % major_seg]
        prv = pts[(i - 1) % major_seg]
        t_vec = (nxt - prv).normalized()
        out_vec = t_vec.cross(plane_n).normalized()
        ring = []
        for j in range(minor_seg):
            b = math.tau * j / minor_seg
            ring.append(bm.verts.new(p + (out_vec * math.cos(b) + plane_n * math.sin(b)) * wire))
        rings.append(ring)
    for i in range(major_seg):
        nxt = rings[(i + 1) % major_seg]
        for j in range(minor_seg):
            k = (j + 1) % minor_seg
            bm.faces.new((rings[i][j], rings[i][k], nxt[k], nxt[j]))


def add_chain_curve(bm, points: list[Vector], step: float, link_len: float,
        link_w: float, wire: float, high: bool):
    """Drape interlocking anchor chain links along a 3D polyline."""
    pts = [Vector(p) for p in points]
    lengths = [0.0]
    for a, b in zip(pts, pts[1:]):
        lengths.append(lengths[-1] + (b - a).length)
    total = lengths[-1]
    count = max(2, int(total / step))
    for i in range(count):
        s = (i + 0.5) * total / count
        seg = 0
        while seg < len(lengths) - 2 and lengths[seg + 1] < s:
            seg += 1
        span = max(lengths[seg + 1] - lengths[seg], 1e-6)
        f = (s - lengths[seg]) / span
        pos = pts[seg].lerp(pts[seg + 1], f)
        tang = (pts[seg + 1] - pts[seg]).normalized()
        add_chain_link(bm, pos, tang, bool(i % 2), link_len, link_w, wire, high)


def add_oriented_strut(bm, a, b, radius: float, segments: int, bevel: float = 0.003,
        taper: float = 1.0):
    """A bevelled cylinder spanning point a to point b."""
    va, vb = Vector(a), Vector(b)
    diff = vb - va
    length = diff.length
    if length < 1e-5:
        return []
    res = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments,
        radius1=radius, radius2=radius * taper, depth=length)
    verts = res["verts"]
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(diff.normalized())
    bmesh.ops.rotate(bm, cent=(0.0, 0.0, 0.0), matrix=quat.to_matrix().to_4x4(), verts=verts)
    bmesh.ops.translate(bm, vec=(va + vb) * 0.5, verts=verts)
    if bevel > 0.0:
        prop.bevel_verts(bm, verts, bevel, 1)
    return verts


def add_storm_lantern(bm, post_x: float, side: int, high: bool):
    """A wrought-iron scroll bracket and hanging hexagonal storm-lantern cage."""
    attach_x = post_x + side * (POST_W * 0.5 - 0.02)
    hang_x = post_x + side * (POST_W * 0.5 + 0.36)
    y = -0.14
    top_z = 2.58
    # Forged wall backplate bolted to the outer face of the pier
    add_cube(bm, (attach_x + side * 0.015, y, top_z - 0.22), (0.04, 0.16, 0.54), 0.008, 2)
    # Horizontal top bracket bar + diagonal curved support strut
    add_cube(bm, ((attach_x + hang_x) * 0.5, y, top_z), (abs(hang_x - attach_x) + 0.08, 0.042, 0.044), 0.006, 2)
    add_oriented_strut(bm, (attach_x + side * 0.02, y, top_z - 0.36),
        (hang_x - side * 0.07, y, top_z - 0.01), 0.018, 6, 0.002)
    # Scroll loop under the bracket arm
    add_torus(bm, (attach_x + side * 0.15, y, top_z - 0.11), 0.068, 0.013, "Y",
        16 if high else 10, 6 if high else 5)
    # Hanging hook ring + two short suspension links
    add_torus(bm, (hang_x, y, top_z - 0.045), 0.036, 0.010, "Y", 14 if high else 10, 5)
    add_chain_link(bm, (hang_x, y, top_z - 0.11), Vector((0, 0, -1)), True, 0.085, 0.046, 0.010, high)
    # Hexagonal storm-lantern cage hanging from z = 2.38 down to 1.80
    cap_z = top_z - 0.20
    top_ring_z = cap_z - 0.11
    bot_ring_z = cap_z - 0.45
    # Vent chimney + stepped rain hood
    add_cylinder(bm, (hang_x, y, cap_z - 0.01), 0.036, 0.07, 6, "Z", 0.004, 0.72)
    add_cylinder(bm, (hang_x, y, cap_z - 0.07), 0.155, 0.09, 6, "Z", 0.005, 0.34)
    # Upper cornice and lower hexagonal lantern pan + drop finial
    add_cylinder(bm, (hang_x, y, top_ring_z), 0.148, 0.032, 6, "Z", 0.004, 1.0)
    add_cylinder(bm, (hang_x, y, bot_ring_z), 0.132, 0.042, 6, "Z", 0.004, 1.08)
    add_cylinder(bm, (hang_x, y, bot_ring_z - 0.045), 0.052, 0.055, 6, "Z", 0.003, 0.18)
    # Inner oil-lamp cup so the open cage has rich silhouette detail
    add_cylinder(bm, (hang_x, y, bot_ring_z + 0.065), 0.054, 0.095, 8 if high else 6, "Z", 0.004, 0.78)
    # Middle horizontal protective cage hoop
    mid_z = (top_ring_z + bot_ring_z) * 0.5
    add_torus(bm, (hang_x, y, mid_z), 0.138, 0.011, "Z", 6, 6 if high else 5)
    # Six vertical forged cage guard bars
    for s in range(6):
        ang = math.tau * s / 6.0
        p_top = (hang_x + math.cos(ang) * 0.132, y + math.sin(ang) * 0.132, top_ring_z - 0.01)
        p_bot = (hang_x + math.cos(ang) * 0.118, y + math.sin(ang) * 0.118, bot_ring_z + 0.01)
        add_oriented_strut(bm, p_top, p_bot, 0.011, 6 if high else 5, 0.002)


def add_crystal_spire(bm, base, tip, r_base: float, r_shoulder: float, sides: int = 6,
        twist: float = 0.0, shoulder_t: float = 0.78, bevel: float = 0.012, high: bool = False):
    """A sharp faceted glacial ice crystal prism with an asymmetric pyramidal apex."""
    va, vb = Vector(base), Vector(tip)
    axis = vb - va
    length = axis.length
    if length < 1e-4:
        return []
    u, v, w = _basis_from_dir(axis)
    # Slight radial irregularity makes each crystal look naturally cleaved, not extruded
    radii_mod = [1.0 + 0.11 * math.sin(s * 2.1 + twist * 3.7) for s in range(sides)]
    rings = []
    for t, r_scale in ((0.0, r_base), (0.34, r_base * 0.52 + r_shoulder * 0.48),
            (shoulder_t, r_shoulder), (0.93, r_shoulder * 0.36)):
        center = va + w * (length * t)
        ring = []
        for s in range(sides):
            ang = math.tau * s / sides + twist
            rr = r_scale * radii_mod[s]
            ring.append(bm.verts.new(center + (u * math.cos(ang) + v * math.sin(ang)) * rr))
        rings.append(ring)
    apex = bm.verts.new(vb)
    for i in range(len(rings) - 1):
        for s in range(sides):
            nxt = (s + 1) % sides
            bm.faces.new((rings[i][s], rings[i][nxt], rings[i + 1][nxt], rings[i + 1][s]))
    for s in range(sides):
        nxt = (s + 1) % sides
        bm.faces.new((rings[-1][s], rings[-1][nxt], apex))
    bm.faces.new(rings[0][::-1])
    verts = [vert for ring in rings for vert in ring] + [apex]
    if bevel > 0.0:
        prop.bevel_verts(bm, verts, bevel, 2 if high else 1)
    return verts


def add_frost_rune(bm, center, outward_y: float, scale: float, kind: int):
    """Carved geometric frost-rune bars inlaid proud onto a glacial crystal facet."""
    cx, cy, cz = center
    t = 0.022 * scale
    d = 0.030
    def bar(x0, z0, x1, z1):
        va = Vector((cx + x0 * scale, cy, cz + z0 * scale))
        vb = Vector((cx + x1 * scale, cy, cz + z1 * scale))
        mid = (va + vb) * 0.5
        diff = vb - va
        ang = math.atan2(diff.x, diff.z)
        verts = add_cube(bm, (0.0, 0.0, 0.0), (t, d, diff.length + t * 0.5), 0.0, 1)
        bmesh.ops.rotate(bm, cent=(0.0, 0.0, 0.0), matrix=Matrix.Rotation(ang, 4, "Y"), verts=verts)
        bmesh.ops.translate(bm, vec=mid, verts=verts)
        prop.bevel_verts(bm, verts, 0.003, 1)

    if kind == 0:
        # Algiz / Frost-Trident bindrune
        bar(0.0, -0.18, 0.0, 0.18)
        bar(0.0, 0.03, -0.11, 0.15)
        bar(0.0, 0.03, 0.11, 0.15)
        bar(-0.08, -0.08, 0.08, -0.08)
    elif kind == 1:
        # Glacial diamond / Ingwaz frost rune
        bar(0.0, 0.16, 0.11, 0.0)
        bar(0.11, 0.0, 0.0, -0.16)
        bar(0.0, -0.16, -0.11, 0.0)
        bar(-0.11, 0.0, 0.0, 0.16)
        bar(0.0, -0.20, 0.0, 0.20)
    else:
        # Keystone starburst frost glyph
        bar(0.0, -0.20, 0.0, 0.20)
        bar(-0.15, 0.11, 0.15, -0.11)
        bar(-0.15, -0.11, 0.15, 0.11)
        bar(0.0, 0.14, 0.09, 0.0)
        bar(0.09, 0.0, 0.0, -0.14)
        bar(0.0, -0.14, -0.09, 0.0)
        bar(-0.09, 0.0, 0.0, 0.14)


def build_seastone(variant: str, bm, high: bool):
    """Drowned Causeway sea-fort masonry: tide-battered granite piers, outer
    buttress cheeks, stepped corbels, and sculpted porous barnacle clusters."""
    for side in (-1, 1):
        x = side * POST_X
        # Heavy tide-battered sea-fort footing plinth
        add_cube(bm, (x, 0.0, 0.12), (POST_W + 0.20, POST_D + 0.20, 0.24), 0.022, 3)
        # Outer sea-wall buttress cheek bracing the pier against ocean surge
        buttress_verts = add_cube(bm, (x + side * 0.34, 0.0, 0.62), (0.28, POST_D + 0.02, 1.24), 0.0, 2)
        for v in buttress_verts:
            if v.co.z > 0.8:
                v.co.x -= side * 0.11
        prop.bevel_verts(bm, buttress_verts, 0.018, 2)
        # Five weathered sea-fort ashlar courses with subtle tidal settle
        z = 0.24
        courses = ((0.64, 0.58, 0.64), (0.58, 0.55, 0.62), (0.60, 0.54, 0.60),
            (0.56, 0.52, 0.60), (0.50, 0.56, 0.62))
        for idx, (h, w, d) in enumerate(courses):
            centre = (x + side * (0.010 if idx % 2 else -0.008),
                0.008 * ((idx % 3) - 1), z + h * 0.5)
            verts = add_cube(bm, centre, (w, d, h), 0.0, 2)
            tilt = math.radians(1.1 * (1 if idx % 2 else -1) * side)
            bmesh.ops.rotate(bm, cent=centre, matrix=Matrix.Rotation(tilt, 4, "Y"), verts=verts)
            prop.bevel_verts(bm, verts, 0.020, 3 if high else 2)
            z += h
        # Projecting sea-fort stone corbel cap cradling the timber lintel
        add_cube(bm, (x, 0.0, 3.16), (POST_W + 0.10, POST_D + 0.12, 0.16), 0.016, 2)
        # Porous barnacle clusters crusted along the tidal waterline & joints
        salt_base = 400 if side < 0 else 700
        # Front face (-Y) tidal barnacle colonies
        barnacle_cluster(bm, (x + side * 0.04, -POST_D * 0.5 - 0.01, 0.42), (0, -1, 0.12),
            0.16, 11 if high else 7, salt_base + 1, high)
        barnacle_cluster(bm, (x - side * 0.08, -POST_D * 0.5 - 0.01, 1.08), (0, -1, 0.08),
            0.14, 9 if high else 6, salt_base + 2, high)
        barnacle_cluster(bm, (x + side * 0.07, -POST_D * 0.5 - 0.01, 1.72), (0, -1, 0.05),
            0.11, 7 if high else 5, salt_base + 3, high)
        # Back face (+Y) tidal barnacle colonies
        barnacle_cluster(bm, (x - side * 0.05, POST_D * 0.5 + 0.01, 0.52), (0, 1, 0.10),
            0.15, 10 if high else 6, salt_base + 4, high)
        barnacle_cluster(bm, (x + side * 0.06, POST_D * 0.5 + 0.01, 1.38), (0, 1, 0.06),
            0.12, 8 if high else 5, salt_base + 5, high)
        # Outer buttress flank and plinth clusters
        barnacle_cluster(bm, (x + side * 0.46, -0.06, 0.56), (side, -0.2, 0.18),
            0.16, 10 if high else 6, salt_base + 6, high)
        barnacle_cluster(bm, (x + side * 0.28, -0.08, 1.56), (side, -0.1, 0.10),
            0.13, 8 if high else 5, salt_base + 7, high)
        # Lower inner corner cluster (kept low & tight, clear of portal sheet)
        barnacle_cluster(bm, (x - side * 0.28, -0.14, 0.40), (-side, -0.25, 0.12),
            0.11, 6 if high else 4, salt_base + 8, high)
    return bm


def build_driftwood(variant: str, bm, high: bool):
    """Heavy broken ship-timber lintel beam, scarfed deck baulks, splintered
    shipwreck ends, and diagonal ship-knee braces."""
    # Main heavy ship-keel timber baulk spanning the piers
    main_verts = add_cube(bm, (0.0, 0.0, LINTEL_Z + 0.02), (3.42, POST_D + 0.08, 0.44), 0.0, 2)
    for v in main_verts:
        # Subtle sag/camber and weathered timber taper along the beam
        bow = -0.032 * (1.0 - min(1.0, (v.co.x / 1.71) ** 2))
        v.co.z += bow
    prop.bevel_verts(bm, main_verts, 0.022, 3 if high else 2)
    # Upper sistered ship-plank timber bolted across the crown of the lintel
    add_cube(bm, (-0.12, 0.02, LINTEL_Z + 0.29), (2.78, POST_D - 0.08, 0.18), 0.016, 2)
    # Broken jagged splintered ship-timber ends protruding asymmetrically past both posts
    splinters = (
        (-1, -1.72, -0.14, LINTEL_Z + 0.10, 0.34, 0.18, 0.18, 8.0),
        (-1, -1.76,  0.12, LINTEL_Z - 0.06, 0.40, 0.20, 0.16, -6.0),
        (-1, -1.66,  0.00, LINTEL_Z + 0.24, 0.26, 0.22, 0.12, 11.0),
        ( 1,  1.74, -0.10, LINTEL_Z - 0.04, 0.38, 0.20, 0.17, -7.0),
        ( 1,  1.70,  0.14, LINTEL_Z + 0.11, 0.32, 0.18, 0.16, 9.0),
        ( 1,  1.64, -0.02, LINTEL_Z + 0.26, 0.24, 0.20, 0.12, -10.0),
    )
    for side, sx, sy, sz, slen, sd, sh, pitch in splinters:
        verts = add_cube(bm, (0.0, 0.0, 0.0), (slen, sd, sh), 0.0, 2)
        for v in verts:
            if v.co.x * side > 0.0:
                v.co.z *= 0.28
                v.co.y *= 0.55
        bmesh.ops.rotate(bm, cent=(0.0, 0.0, 0.0),
            matrix=Matrix.Rotation(math.radians(pitch), 4, "Y"), verts=verts)
        bmesh.ops.translate(bm, vec=Vector((sx, sy, sz)), verts=verts)
        prop.bevel_verts(bm, verts, 0.010, 1)
    # Heavy carved ship-knee diagonal timber braces tucking outer corners under the lintel
    for side in (-1, 1):
        knee = add_cube(bm, (0.0, 0.0, 0.0), (0.18, POST_D - 0.14, 0.52), 0.0, 2)
        bmesh.ops.rotate(bm, cent=(0.0, 0.0, 0.0),
            matrix=Matrix.Rotation(math.radians(side * 34.0), 4, "Y"), verts=knee)
        bmesh.ops.translate(bm, vec=Vector((side * (POST_X - 0.24), 0.0, 3.03)), verts=knee)
        prop.bevel_verts(bm, knee, 0.014, 2)
        # Weathered oak treenail dowels proud on the front face of the lintel
        for dx in (0.36, 0.96):
            add_cylinder(bm, (side * dx, -POST_D * 0.5 - 0.04, LINTEL_Z + 0.02),
                0.028, 0.06, 8, "Y", 0.005)
    return bm


def build_seairon(variant: str, bm, high: bool):
    """Corroded iron lintel straps, heavy rivets, draped interlocking anchor
    chains along both piers, and a hanging storm-lantern cage on each post."""
    # Four heavy corroded iron bands strapping the broken ship-timber lintel
    for x_band in (-1.30, -0.66, 0.66, 1.30):
        add_cube(bm, (x_band, 0.0, LINTEL_Z + 0.03), (0.11, POST_D + 0.13, 0.50), 0.010, 2)
        for face_y in (-1, 1):
            for dz in (-0.14, 0.14):
                add_sphere(bm, (x_band, face_y * (POST_D * 0.5 + 0.07), LINTEL_Z + 0.03 + dz),
                    0.024, 8 if high else 6, 6, (1.0, 0.7, 1.0))
    # Central iron keel-clasp plate & heavy mooring ring at center of lintel
    add_cube(bm, (0.0, 0.0, LINTEL_Z + 0.04), (0.28, POST_D + 0.12, 0.56), 0.012, 2)
    add_torus(bm, (0.0, -POST_D * 0.5 - 0.09, LINTEL_Z - 0.06), 0.105, 0.022, "Y",
        20 if high else 14, 7 if high else 5)
    for side in (-1, 1):
        x = side * POST_X
        # Lower iron tide-clamp collar and upper pier mooring collar
        add_cube(bm, (x, 0.0, 0.86), (POST_W + 0.08, POST_D + 0.08, 0.075), 0.010, 2)
        add_cube(bm, (x, 0.0, 2.94), (POST_W + 0.08, POST_D + 0.08, 0.080), 0.010, 2)
        # Mooring eyelet rings on front face of each pier
        add_torus(bm, (x - side * 0.10, -POST_D * 0.5 - 0.055, 2.94), 0.065, 0.016, "X",
            16 if high else 12, 6 if high else 5)
        add_torus(bm, (x + side * 0.14, -POST_D * 0.5 - 0.055, 0.86), 0.065, 0.016, "X",
            16 if high else 12, 6 if high else 5)
        # Draped rusted anchor chain descending in a sweeping curve down the front/side pier
        chain_front = [
            Vector((x - side * 0.10, -POST_D * 0.5 - 0.06, 2.88)),
            Vector((x - side * 0.18, -POST_D * 0.5 - 0.12, 2.38)),
            Vector((x - side * 0.06, -POST_D * 0.5 - 0.13, 1.85)),
            Vector((x + side * 0.10, -POST_D * 0.5 - 0.10, 1.32)),
            Vector((x + side * 0.14, -POST_D * 0.5 - 0.06, 0.90)),
            Vector((x + side * 0.24, -POST_D * 0.5 + 0.04, 0.42)),
            Vector((x + side * 0.34, -0.14, 0.18)),
        ]
        add_chain_curve(bm, chain_front, step=0.092, link_len=0.132, link_w=0.072,
            wire=0.015, high=high)
        # Short secondary swag chain hanging from the lintel band to the pier collar
        swag = [
            Vector((side * 0.66, -POST_D * 0.5 - 0.06, LINTEL_Z - 0.20)),
            Vector((side * 0.88, -POST_D * 0.5 - 0.11, 2.98)),
            Vector((x - side * 0.12, -POST_D * 0.5 - 0.07, 2.94)),
        ]
        add_chain_curve(bm, swag, step=0.088, link_len=0.122, link_w=0.066,
            wire=0.014, high=high)
        # Hanging storm-lantern cage on outer flank of each post
        add_storm_lantern(bm, x, side, high)
    return bm


def build_glacier_slate(variant: str, bm, high: bool):
    """Dark exposed slate-basalt footing bases and sheared bedrock buttresses
    from which the Pale Gorge glacial ice pillars erupt."""
    sides = 7 if high else 6
    for side in (-1, 1):
        x = side * POST_X
        # Broad sheared bedrock footing pedestal
        add_cube(bm, (x, 0.0, 0.13), (POST_W + 0.26, POST_D + 0.26, 0.26), 0.024, 2)
        # Fractured jagged dark slate slabs clasping the erupting ice column base
        outcrops = (
            (x + side * 0.24, -0.16, 0.42, 0.26, 0.72, 0.78, 12.0 * side, -8.0),
            (x + side * 0.30,  0.14, 0.38, 0.25, 0.64, 0.72, 16.0 * side,  9.0),
            (x - side * 0.16,  0.22, 0.34, 0.22, 0.58, 0.74, -8.0 * side, 10.0),
            (x - side * 0.14, -0.22, 0.28, 0.20, 0.46, 0.76, -6.0 * side, -7.0),
            (x + side * 0.46,  0.00, 0.20, 0.20, 0.40, 0.66, 24.0 * side,  0.0),
        )
        for idx, (ox, oy, oz, rad, h, tap, ry, rx) in enumerate(outcrops):
            verts = rough_prism(bm, (0.0, 0.0, 0.0), rad, h, sides,
                salt=idx * 4.3 + side * 11.0, taper=tap)
            rot = Matrix.Rotation(math.radians(ry), 4, "Y") @ Matrix.Rotation(math.radians(rx), 4, "X")
            bmesh.ops.rotate(bm, cent=(0.0, 0.0, 0.0), matrix=rot, verts=verts)
            bmesh.ops.translate(bm, vec=Vector((ox, oy, oz)), verts=verts)
            for v in verts:
                if v.co.z < 0.0:
                    v.co.z = 0.0
    return bm


def build_glacier_ice(variant: str, bm, high: bool):
    """Jagged multi-faceted sapphire glacial ice pillars erupting from dark
    slate bases, crowned by an interlocking fractured crystal arch, hanging
    crystalline icicles, and carved silver-frost runes."""
    bvl = 0.011 if high else 0.007
    for side in (-1, 1):
        x = side * POST_X
        # Massive primary vertical hexagonal ice pillar core (staying clear of x in [-0.98, 0.98])
        add_crystal_spire(bm, (x, 0.0, 0.16), (x + side * 0.04, 0.0, 3.68),
            0.31, 0.28, sides=6, twist=0.26 * side, shoulder_t=0.84, bevel=bvl, high=high)
        # Flanking splayed multi-faceted crystal spears erupting out of the bedrock
        shards = (
            # Outer tall soaring crown horn
            ((x + side * 0.22, -0.06, 0.24), (x + side * 0.56, -0.10, 3.55), 0.20, 0.15, 0.80, 0.78),
            # Front-outer facet column
            ((x + side * 0.16, -0.20, 0.20), (x + side * 0.34, -0.32, 2.52), 0.17, 0.13, 0.45, 0.76),
            # Back-outer buttress crystal
            ((x + side * 0.18,  0.18, 0.20), (x + side * 0.42,  0.30, 2.84), 0.19, 0.14, 1.15, 0.78),
            # Lower outward jagged frost spur
            ((x + side * 0.26, -0.12, 0.28), (x + side * 0.58, -0.22, 1.48), 0.15, 0.10, 0.12, 0.72),
            # Mid-height inner-front beveled ice rib (keeps x >= 1.00)
            ((x - side * 0.14, -0.18, 0.24), (x - side * 0.16, -0.24, 2.98), 0.14, 0.12, 0.92, 0.82),
            # Mid-height inner-back ice rib
            ((x - side * 0.14,  0.18, 0.24), (x - side * 0.15,  0.24, 3.04), 0.14, 0.12, 0.55, 0.82),
        )
        for base_p, tip_p, rb, rs, tw, st in shards:
            add_crystal_spire(bm, base_p, tip_p, rb, rs, sides=6, twist=tw * side,
                shoulder_t=st, bevel=bvl, high=high)
        # Interlocking fractured crystal arch ribs meeting at the chevron keystone
        # Primary lower arch rib
        add_crystal_spire(bm, (x + side * 0.18, 0.0, 3.16), (-side * 0.24, 0.0, 3.66),
            0.27, 0.23, sides=6, twist=0.52 * side, shoulder_t=0.80, bevel=bvl, high=high)
        # Upper sweeping crown crystal crossing over the keystone
        add_crystal_spire(bm, (x + side * 0.30, -0.08, 3.32), (-side * 0.12, -0.06, 3.92),
            0.20, 0.15, sides=6, twist=0.18 * side, shoulder_t=0.76, bevel=bvl, high=high)
        # Back-side locking arch shard for full 3D thickness from both sides
        add_crystal_spire(bm, (x + side * 0.24,  0.12, 3.24), (-side * 0.10,  0.10, 3.78),
            0.19, 0.15, sides=6, twist=0.86 * side, shoulder_t=0.78, bevel=bvl, high=high)
        # Pointed faceted rune-stele crystal slab + carved silver-frost runes on front and back
        for face_y in (-1, 1):
            ry = face_y * 0.275
            tablet = add_cube(bm, (0.0, 0.0, 0.0), (0.27, 0.07, 1.92), 0.0, 2)
            for v in tablet:
                if abs(v.co.z) > 0.80:
                    v.co.x *= 0.45
                    v.co.y *= 0.55
            bmesh.ops.translate(bm, vec=Vector((x, ry, 1.98)), verts=tablet)
            prop.bevel_verts(bm, tablet, 0.012, 2 if high else 1)
            add_frost_rune(bm, (x, ry + face_y * 0.036, 1.32), float(face_y), 0.90, 0)
            add_frost_rune(bm, (x, ry + face_y * 0.036, 1.98), float(face_y), 0.94, 1)
            add_frost_rune(bm, (x, ry + face_y * 0.036, 2.64), float(face_y), 0.88, 0)
    # Central interlocking glacial keystone crystal cluster + starburst frost rune
    add_crystal_spire(bm, (0.0, 0.0, 3.16), (0.0, 0.0, 4.02),
        0.24, 0.19, sides=6, twist=0.0, shoulder_t=0.72, bevel=bvl, high=high)
    add_crystal_spire(bm, (0.0, -0.02, 3.56), (0.0, -0.04, 2.94),
        0.19, 0.14, sides=6, twist=0.52, shoulder_t=0.68, bevel=bvl, high=high)
    for face_y in (-1, 1):
        add_frost_rune(bm, (0.0, face_y * 0.24, 3.50), float(face_y), 1.05, 2)
    # Hanging crystalline icicles along front and back eaves of the fractured arch
    # Positioned at y = +-0.20 so they frame the opening cleanly in front/behind the sheet
    icicle_specs = (
        (-1.12, 3.14, 0.34, 0.052),
        (-0.84, 3.22, 0.42, 0.058),
        (-0.56, 3.30, 0.30, 0.046),
        (-0.30, 3.36, 0.38, 0.052),
        ( 0.30, 3.36, 0.36, 0.052),
        ( 0.58, 3.30, 0.28, 0.044),
        ( 0.86, 3.22, 0.44, 0.058),
        ( 1.14, 3.14, 0.32, 0.050),
    )
    for idx, (ix, iz, ilen, irad) in enumerate(icicle_specs):
        for face_y in (-1, 1):
            y_pos = face_y * (0.20 + 0.02 * (idx % 2))
            len_mod = ilen * (1.0 if face_y < 0 else 0.86)
            add_crystal_spire(bm, (ix, y_pos, iz + 0.06), (ix, y_pos, iz - len_mod),
                irad, irad * 0.58, sides=5, twist=idx * 0.7, shoulder_t=0.58,
                bevel=0.004 if high else 0.0, high=high)
    # Outer flank icicles hanging off the splayed shoulder spurs
    for side in (-1, 1):
        for ix, iz, ilen in ((side * 1.56, 2.32, 0.36), (side * 1.68, 1.38, 0.28)):
            add_crystal_spire(bm, (ix, -0.14, iz), (ix, -0.14, iz - ilen),
                0.045, 0.026, sides=5, twist=0.4 * side, shoulder_t=0.55,
                bevel=0.004 if high else 0.0, high=high)
    return bm


BUILDERS = {
    "granite": build_granite, "basalt": build_basalt, "flesh": build_flesh,
    "bone": build_bone, "iron": build_iron,
    "seastone": build_seastone, "driftwood": build_driftwood, "seairon": build_seairon,
    "glacier_slate": build_glacier_slate, "glacier_ice": build_glacier_ice,
}


# --- relief and pigment -----------------------------------------------------


def relief(group: str, co: np.ndarray) -> np.ndarray:
    x, y, z = co[:, 0], co[:, 1], co[:, 2]
    if group in ("granite", "basalt"):
        chisel = cave.fbm(x * 60.0, y * 60.0, z * 60.0, 3) - 0.5
        pits = cave.fbm(x * 160.0, y * 160.0, z * 160.0, 2) - 0.5
        scale = 1.0 if group == "granite" else 1.8
        return scale * (0.0022 * chisel + 0.0009 * pits)
    if group == "seastone":
        # Salt-eroded granite pits + porous calcified barnacle micro-ridges
        erosion = cave.fbm(x * 42.0, y * 42.0, z * 48.0, 3, salt=21.0) - 0.5
        pores = cave.fbm(x * 145.0, y * 145.0, z * 145.0, 2, salt=43.0) - 0.5
        return 0.0042 * erosion + 0.0018 * pores
    if group == "driftwood":
        # Deep longitudinal ship-oak grain running along the lintel (X axis)
        grain = cave.fbm(x * 8.5, y * 72.0, z * 72.0, 4, salt=67.0) - 0.5
        checks = cave.fbm(x * 26.0, y * 140.0, z * 140.0, 2, salt=91.0) - 0.5
        return 0.0036 * grain + 0.0011 * checks
    if group == "seairon":
        # Pitted salt-water rust scale and hammered iron texture
        scale_pit = cave.fbm(x * 52.0, y * 52.0, z * 52.0, 3, salt=113.0) - 0.5
        flakes = cave.fbm(x * 145.0, y * 145.0, z * 145.0, 2, salt=137.0) - 0.5
        return 0.0018 * scale_pit + 0.0007 * flakes
    if group == "glacier_slate":
        # Laminated dark slate cleavage planes
        strata = cave.fbm(x * 28.0, y * 28.0, z * 88.0, 3, salt=171.0) - 0.5
        grit = cave.fbm(x * 130.0, y * 130.0, z * 130.0, 2, salt=193.0) - 0.5
        return 0.0032 * strata + 0.0010 * grit
    if group == "glacier_ice":
        # Crisp conchoidal ice cleavage facets without muddying glassy planes
        cleave = cave.fbm(x * 18.0, y * 18.0, z * 24.0, 3, salt=229.0) - 0.5
        frost = cave.fbm(x * 95.0, y * 95.0, z * 95.0, 2, salt=251.0) - 0.5
        return 0.0014 * cleave + 0.0004 * frost
    if group == "bone":
        pores = cave.fbm(x * 130.0, y * 130.0, z * 130.0, 3) - 0.5
        return 0.0014 * pores
    if group == "flesh":
        wrinkle = cave.fbm(x * 34.0, y * 34.0, z * 34.0, 4) - 0.5
        fine = cave.fbm(x * 110.0, y * 110.0, z * 110.0, 2) - 0.5
        return 0.0032 * wrinkle + 0.0008 * fine
    hammer = cave.fbm(x * 40.0, y * 40.0, z * 40.0, 3) - 0.5
    return 0.0020 * hammer


def displace(obj, group: str) -> None:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    cuts = 1 if group in ("seastone", "seairon", "glacier_ice") else 2
    bmesh.ops.subdivide_edges(bm, edges=list(bm.edges), cuts=cuts, use_grid_fill=True)
    bm.normal_update()
    co = np.array([(v.co.x, v.co.y, v.co.z) for v in bm.verts])
    heights = relief(group, co)
    for vert, height in zip(bm.verts, heights):
        vert.co += vert.normal * float(height)
    bm.normal_update()
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.shade_smooth()


def pigment_graph(nodes, links, group: str):
    coord = nodes.new("ShaderNodeTexCoord")
    gain = nodes.new("ShaderNodeTexNoise")
    gain.inputs["Scale"].default_value = 5.0
    gain.inputs["Detail"].default_value = 7.0
    gain.inputs["Roughness"].default_value = 0.6
    links.new(coord.outputs["Object"], gain.inputs["Vector"])
    if group == "granite":
        # Coursed stone: grey with a warm cast, dark mineral speckle, and moss
        # settling where the noise pools - pigment, never a green light.
        speckle = cave._range(nodes, links, gain.outputs["Fac"], 0.30, 0.86)
        stone = cave._mix(nodes, links, "MIX", speckle,
            (0.066, 0.064, 0.057), (0.178, 0.170, 0.152))
        # Moss pools where the noise does and only there: at full weight the
        # whole post turns copper-green, so the tint stays a stain.
        moss = cave._range(nodes, links, gain.outputs["Fac"], 0.74, 0.99)
        base = cave._mix(nodes, links, "MULTIPLY", moss, stone, (0.70, 0.78, 0.58))
        return base, pbr.remap(nodes, links, speckle, 0.74, 0.95)
    if group == "basalt":
        speckle = cave._range(nodes, links, gain.outputs["Fac"], 0.28, 0.90)
        base = cave._mix(nodes, links, "MIX", speckle,
            (0.020, 0.019, 0.022), (0.070, 0.062, 0.066))
        return base, pbr.remap(nodes, links, speckle, 0.74, 0.95)
    if group == "bone":
        stain = cave._range(nodes, links, gain.outputs["Fac"], 0.30, 0.82)
        base = cave._mix(nodes, links, "MIX", stain,
            (0.098, 0.090, 0.066), (0.290, 0.264, 0.196))
        return base, pbr.remap(nodes, links, stain, 0.46, 0.74)
    if group == "flesh":
        sinew = cave._range(nodes, links, gain.outputs["Fac"], 0.36, 0.90)
        base = cave._mix(nodes, links, "MIX", sinew,
            (0.072, 0.011, 0.014), (0.235, 0.055, 0.052))
        return base, pbr.remap(nodes, links, sinew, 0.30, 0.58)
    if group == "seastone":
        # Dark rain-slick coastal granite, pale calcified barnacle craters, sea-verdigris pockets
        geom = nodes.new("ShaderNodeNewGeometry")
        fine = nodes.new("ShaderNodeTexNoise")
        fine.inputs["Scale"].default_value = 14.0
        fine.inputs["Detail"].default_value = 7.0
        fine.inputs["Roughness"].default_value = 0.68
        links.new(coord.outputs["Object"], fine.inputs["Vector"])
        speckle = cave._range(nodes, links, gain.outputs["Fac"], 0.25, 0.84)
        stone = cave._mix(nodes, links, "MIX", speckle,
            (0.017, 0.023, 0.028), (0.062, 0.072, 0.076))
        # Damp sea-verdigris & kelp stain pooling in coastal masonry pockets
        verdigris = cave._range(nodes, links, fine.outputs["Fac"], 0.58, 0.84)
        stained = cave._mix(nodes, links, "MIX", verdigris, stone, (0.026, 0.082, 0.066))
        # Pale calcified barnacle shells lighting up high-curvature barnacle clusters & worn rims
        crust = cave._range(nodes, links, geom.outputs["Pointiness"], 0.542, 0.595)
        base = cave._mix(nodes, links, "MIX", crust, stained, (0.280, 0.272, 0.226))
        # Wet stone is slick (0.34..0.58), calcified barnacles stay chalky matte (0.86)
        wet_rough = pbr.remap(nodes, links, speckle, 0.34, 0.58)
        rough_mix = nodes.new("ShaderNodeMix")
        rough_mix.data_type = "FLOAT"
        links.new(crust, cave.socket(rough_mix.inputs, "Factor_Float"))
        links.new(wet_rough, cave.socket(rough_mix.inputs, "A_Float"))
        cave.socket(rough_mix.inputs, "B_Float").default_value = 0.86
        return base, cave.socket(rough_mix.outputs, "Result_Float")
    if group == "driftwood":
        # Dark waterlogged ship-oak timber with stretched wood grain & salt-bleached ridges
        grain_map = nodes.new("ShaderNodeMapping")
        grain_map.inputs["Scale"].default_value = (1.2, 11.0, 11.0)
        links.new(coord.outputs["Object"], grain_map.inputs["Vector"])
        wood_noise = nodes.new("ShaderNodeTexNoise")
        wood_noise.inputs["Scale"].default_value = 4.5
        wood_noise.inputs["Detail"].default_value = 8.0
        wood_noise.inputs["Roughness"].default_value = 0.68
        links.new(grain_map.outputs["Vector"], wood_noise.inputs["Vector"])
        geom = nodes.new("ShaderNodeNewGeometry")
        grain = cave._range(nodes, links, wood_noise.outputs["Fac"], 0.26, 0.82)
        oak = cave._mix(nodes, links, "MIX", grain,
            (0.028, 0.021, 0.015), (0.112, 0.088, 0.064))
        bleach = cave._range(nodes, links, geom.outputs["Pointiness"], 0.52, 0.59)
        base = cave._mix(nodes, links, "MIX", bleach, oak, (0.175, 0.162, 0.138))
        return base, pbr.remap(nodes, links, grain, 0.58, 0.88)
    if group == "seairon":
        # Corroded maritime iron with heavy salt-rust & oxidized verdigris pockets
        patina = nodes.new("ShaderNodeTexNoise")
        patina.inputs["Scale"].default_value = 14.0
        patina.inputs["Detail"].default_value = 6.0
        patina.inputs["Roughness"].default_value = 0.62
        links.new(coord.outputs["Object"], patina.inputs["Vector"])
        rust = cave._range(nodes, links, gain.outputs["Fac"], 0.34, 0.78)
        iron_rust = cave._mix(nodes, links, "MIX", rust,
            (0.036, 0.040, 0.045), (0.168, 0.068, 0.028))
        verd = cave._range(nodes, links, patina.outputs["Fac"], 0.66, 0.88)
        base = cave._mix(nodes, links, "MIX", verd, iron_rust, (0.056, 0.148, 0.126))
        return base, pbr.remap(nodes, links, rust, 0.36, 0.76)
    if group == "glacier_slate":
        # Dark exposed slate-basalt bedrock dusted with silver-blue hoarfrost
        geom = nodes.new("ShaderNodeNewGeometry")
        speckle = cave._range(nodes, links, gain.outputs["Fac"], 0.25, 0.85)
        slate = cave._mix(nodes, links, "MIX", speckle,
            (0.022, 0.027, 0.036), (0.074, 0.084, 0.102))
        frost = cave._range(nodes, links, geom.outputs["Pointiness"], 0.525, 0.59)
        base = cave._mix(nodes, links, "MIX", frost, slate, (0.340, 0.430, 0.530))
        return base, pbr.remap(nodes, links, speckle, 0.62, 0.90)
    if group == "glacier_ice":
        # Translucent-look sapphire crevices -> glacial cyan facets -> bright silver-frost ridges & runes
        geom = nodes.new("ShaderNodeNewGeometry")
        warp = nodes.new("ShaderNodeTexNoise")
        warp.inputs["Scale"].default_value = 2.6
        warp.inputs["Detail"].default_value = 4.0
        links.new(coord.outputs["Object"], warp.inputs["Vector"])
        warped_vec = nodes.new("ShaderNodeVectorMath")
        warped_vec.operation = "MULTIPLY_ADD"
        links.new(warp.outputs["Color"], warped_vec.inputs[0])
        warped_vec.inputs[1].default_value = (0.28, 0.28, 0.28)
        links.new(coord.outputs["Object"], warped_vec.inputs[2])
        cracks = nodes.new("ShaderNodeTexVoronoi")
        cracks.feature = "DISTANCE_TO_EDGE"
        cracks.inputs["Scale"].default_value = 3.2
        links.new(warped_vec.outputs["Vector"], cracks.inputs["Vector"])
        depth = cave._range(nodes, links, gain.outputs["Fac"], 0.24, 0.82)
        sapphire = cave._mix(nodes, links, "MIX", depth,
            (0.018, 0.088, 0.285), (0.135, 0.440, 0.720))
        # Subtle hairline internal ice fracture veins (not heavy webbing)
        vein_inv = cave._range(nodes, links, cracks.outputs["Distance"], 0.0, 0.026)
        vein = nodes.new("ShaderNodeMath")
        vein.operation = "MULTIPLY"
        inv = nodes.new("ShaderNodeMath")
        inv.operation = "SUBTRACT"
        inv.inputs[0].default_value = 1.0
        links.new(vein_inv, inv.inputs[1])
        links.new(inv.outputs["Value"], vein.inputs[0])
        vein.inputs[1].default_value = 0.55
        fractured = cave._mix(nodes, links, "MIX", vein.outputs["Value"], sapphire, (0.560, 0.830, 0.960))
        # Sharp bevelled crystal edges & proud carved frost runes catch silver-white hoarfrost
        ridge = cave._range(nodes, links, geom.outputs["Pointiness"], 0.522, 0.580)
        base = cave._mix(nodes, links, "MIX", ridge, fractured, (0.760, 0.920, 0.990))
        # Glassy sapphire ice (0.11..0.16) rising subtly to frosted edges/runes (0.28)
        rough_base = pbr.remap(nodes, links, depth, 0.11, 0.16)
        rough_mix = nodes.new("ShaderNodeMix")
        rough_mix.data_type = "FLOAT"
        links.new(ridge, cave.socket(rough_mix.inputs, "Factor_Float"))
        links.new(rough_base, cave.socket(rough_mix.inputs, "A_Float"))
        cave.socket(rough_mix.inputs, "B_Float").default_value = 0.28
        return base, cave.socket(rough_mix.outputs, "Result_Float")
    rust = cave._range(nodes, links, gain.outputs["Fac"], 0.40, 0.88)
    base = cave._mix(nodes, links, "MIX", rust,
        (0.045, 0.047, 0.052), (0.115, 0.070, 0.048))
    return base, pbr.remap(nodes, links, rust, 0.34, 0.62)


# --- build, bake, preview, export -------------------------------------------


def build_all() -> list:
    made = []
    for spec in VARIANTS:
        groups = {}
        for group in spec["groups"]:
            builder = BUILDERS[group]
            low = prop.finish(f"{spec['node']}_{group}_low",
                builder(spec["id"], bmesh.new(), False))
            high = prop.finish(f"{spec['node']}_{group}_high",
                builder(spec["id"], bmesh.new(), True), smooth=True)
            displace(high, group)
            cave.smart_uv(low, CELLS[group][spec["id"]])
            groups[group] = (low, high)
            log(spec["id"], group, "low", cave.triangles(low), "high", cave.triangles(high))
        made.append({"spec": spec, "groups": groups})
    return made


def _material_name(group: str) -> str:
    return "Gate_" + "".join(part.capitalize() for part in group.split("_"))


def _cage_for(variant_id: str, group: str) -> float:
    if group == "seairon":
        return 0.024
    if group == "glacier_ice":
        return 0.032
    if group in ("seastone", "driftwood", "glacier_slate"):
        return 0.055
    return 0.10 + 0.04 * float(variant_id == "demons")


def bake_all(made: list, out_dir: Path, work: Path, report: dict) -> None:
    for group in TEX:
        pieces = []
        for index, entry in enumerate(made):
            if group not in entry["groups"]:
                continue
            low, high = entry["groups"][group]
            offset = index * SPACING
            low.location.x = offset
            high.location.x = offset
            pieces.append({"low": low, "high": high, "offset": offset,
                "cage": _cage_for(entry["spec"]["id"], group)})
        if not pieces:
            continue
        graph = (lambda nodes, links, _group=group: pigment_graph(nodes, links, _group))
        baked = pbr.bake_group(pieces, work, f"gate_{group}", TEX[group],
            METALLIC[group], graph)
        material = cave.final_material(_material_name(group), baked["files"])
        pbr.ship(out_dir, f"gate_{group}", baked, report, METALLIC[group], key=group)
        for entry in made:
            if group not in entry["groups"]:
                continue
            low, high = entry["groups"][group]
            low.data.materials.clear()
            low.data.materials.append(material)
            low.location.x = 0.0
            bpy.data.objects.remove(high, do_unlink=True)


def stage_preview(objects: list):
    scene = bpy.context.scene
    span = 0.0
    for obj in objects:
        obj.location.x = span + obj.dimensions.x * 0.5
        span += obj.dimensions.x + 1.4
    centre = (span - 1.4) * 0.5
    bpy.ops.mesh.primitive_plane_add(size=80.0, location=(centre, 0.0, -0.002))
    ground = bpy.context.active_object
    ground_mat = bpy.data.materials.new("PreviewGround")
    ground_mat.use_nodes = True
    ground_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"] \
        .default_value = (0.040, 0.036, 0.030, 1.0)
    ground.data.materials.append(ground_mat)
    for name, at, energy, colour, size in (
            ("Key", (centre - 3.4, -4.6, 4.2), 900.0, (1.0, 0.82, 0.60), 2.6),
            ("Fill", (centre + 4.2, -3.2, 2.8), 320.0, (0.66, 0.76, 1.0), 3.0),
            ("Rim", (centre + 0.6, 3.6, 3.4), 520.0, (1.0, 0.44, 0.28), 2.4)):
        light = bpy.data.lights.new(name, "AREA")
        light.energy = energy
        light.color = colour
        light.size = size
        obj = bpy.data.objects.new(name, light)
        obj.location = at
        direction = Vector((centre, 0.0, 1.3)) - Vector(at)
        obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(obj)
    scene.world.color = (0.070, 0.066, 0.062)
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "None"
    scene.render.image_settings.color_mode = "RGB"
    return centre, span


def render_preview(objects: list, work: Path) -> None:
    scene = bpy.context.scene
    centre, span = stage_preview(objects)
    camera_data = bpy.data.cameras.new("PreviewCamera")
    camera_data.lens = 42.0
    camera = bpy.data.objects.new("PreviewCamera", camera_data)
    scene.collection.objects.link(camera)
    scene.camera = camera
    half_angle = math.atan(18.0 / camera_data.lens)
    distance = (span * 0.58) / math.tan(half_angle) * 1.06
    target = Vector((centre, 0.0, 1.80))
    camera.location = (centre, -distance, 1.95)
    camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.resolution_x = 1500
    scene.render.resolution_y = 900
    scene.cycles.samples = 128
    scene.render.filepath = str(work / "preview_gates.png")
    bpy.ops.render.render(write_still=True)
    log("preview", scene.render.filepath)
    # A close pass on the wood's own gate, where the coursing is read.
    first = objects[0]
    camera_data.lens = 50.0
    camera.location = (first.location.x - 2.1, -4.1, 1.85)
    target = Vector((first.location.x - 0.55, 0.0, 1.75))
    camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 900
    scene.cycles.samples = 160
    scene.render.filepath = str(work / "preview_gate_close.png")
    bpy.ops.render.render(write_still=True)
    log("preview", scene.render.filepath)
    # Beauty closeups of the Causeway and Glacier gates
    for idx, label in ((3, "causeway"), (4, "glacier")):
        if idx >= len(objects):
            continue
        obj = objects[idx]
        camera_data.lens = 45.0
        camera.location = (obj.location.x - 1.75, -4.65, 2.05)
        target = Vector((obj.location.x, 0.0, 1.90))
        camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x = 1100
        scene.render.resolution_y = 900
        scene.cycles.samples = 96
        scene.render.filepath = str(work / f"preview_gate_{label}.png")
        bpy.ops.render.render(write_still=True)
        log("preview", scene.render.filepath)


def main() -> None:
    started = time.time()
    out_dir, work = _args()
    work.mkdir(parents=True, exist_ok=True)
    (out_dir / "textures").mkdir(parents=True, exist_ok=True)
    report = {
        "generator": "tools/prepare_gate_assets.py",
        "builder": "python tools/build_gate_assets.py",
        "blender": bpy.app.version_string,
        "seed": SEED,
        "license": "CC BY-NC-SA 4.0 (LICENSE.md section 3); original geometry and bakes",
        "conventions": {
            "axes": "Godot +Y up; the gate faces -Z; stands on its origin",
            "opening": "2.0 m wide, 2.9 m tall: the runtime lays the biome's sheet in it",
            "albedo": "sRGB, pigment only (no baked lighting)",
            "normal": "OpenGL tangent (+Y green up)",
            "orm": "R occlusion, G roughness, B metallic (glTF metallicRoughness)",
        },
        "variants": {},
        "textures": {},
    }
    cave.reset_scene()
    made = build_all()
    bake_all(made, out_dir, work, report)
    objects = []
    for entry in made:
        joined = pbr.join_group([entry["groups"][group][0] for group in entry["spec"]["groups"]],
            entry["spec"]["node"])
        prop.triangulate(joined)
        objects.append(joined)
    for obj, entry in zip(objects, made):
        co = np.empty(len(obj.data.vertices) * 3, np.float32)
        obj.data.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        godot = np.stack([co[:, 0], co[:, 2], -co[:, 1]], axis=-1)
        report["variants"][entry["spec"]["id"]] = {
            "node": obj.name,
            "triangles": cave.triangles(obj),
            "materials": sorted(slot.name for slot in obj.data.materials),
            "min": [round(float(v), 4) for v in godot.min(axis=0)],
            "max": [round(float(v), 4) for v in godot.max(axis=0)],
        }
    render_preview(objects, work)
    path = out_dir / "ironwood_gates.glb"
    cave.export_glb(path, objects, vertex_colours=False)
    report["file"] = {"name": path.name, "sha256": cave.sha256(path),
        "bytes": path.stat().st_size}
    report["build_seconds"] = round(time.time() - started, 1)
    (out_dir / "ironwood_gates.json").write_text(json.dumps(report, indent=1) + "\n",
        encoding="utf-8")
    log("done", report["build_seconds"], "s")


if __name__ == "__main__":
    main()
