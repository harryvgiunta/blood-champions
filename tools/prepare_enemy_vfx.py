"""Build the original shared combat VFX mesh library in a dedicated Blender process.

Run from the repository root:
  blender --background --python-exit-code 1 --python tools/prepare_enemy_vfx.py
No downloaded inputs, add-ons, textures, runtime geometry or hidden source files.
Geometry is authored in Godot coordinates, converted to Blender coordinates in
vertices, then exported Y-up with an identity object transform. Flat facets and
padded triangle UV islands suit emissives; trail_tube has continuous cylinder UVs.
"""

import argparse
import hashlib
import json
import math
from pathlib import Path
import random
import struct
import sys

import bmesh
import bpy
from mathutils import Vector


SEED = 907214
TOOL_VERSION = 2
TRIANGLE_BUDGET = 384
ROOT = Path(__file__).resolve().parents[1]
TAU = math.tau


class Shape:
    """Indexed triangle geometry in meters, Y-up, forward -Z."""

    def __init__(self):
        self.vertices = []
        self.faces = []

    def vertex(self, point):
        self.vertices.append(tuple(point))
        return len(self.vertices) - 1

    def triangle(self, a, b, c):
        self.faces.append((a, b, c))

    def quad(self, a, b, c, d):
        self.triangle(a, b, c)
        self.triangle(a, c, d)

    def join_loops(self, first, second):
        for i, a in enumerate(first):
            j = (i + 1) % len(first)
            self.quad(a, first[j], second[j], second[i])

    def bounds(self):
        return bounds(self.vertices)

    def center(self):
        low, high = self.bounds()
        center = [(a + b) * 0.5 for a, b in zip(low, high)]
        self.vertices = [tuple(p[i] - center[i] for i in range(3))
                         for p in self.vertices]
        return self

    def radial_unit(self, axes):
        radius = max(math.hypot(*(p[i] for i in axes)) for p in self.vertices)
        self.vertices = [tuple(v / radius if i in axes else v
                               for i, v in enumerate(p)) for p in self.vertices]
        return self


def bounds(points):
    return ([min(p[i] for p in points) for i in range(3)],
            [max(p[i] for p in points) for i in range(3)])


def spear(sides, levels, star=False):
    shape = Shape()
    tail = shape.vertex((0, 0, 0.5))
    loops = []
    for z, radius, twist, aspect in levels:
        loop = []
        for i in range(sides):
            angle = TAU * i / sides + twist
            r = radius * (0.36 if star and i % 2 else 1.0)
            loop.append(shape.vertex((r * math.cos(angle),
                                      r * math.sin(angle) * aspect, z)))
        loops.append(loop)
    for i in range(sides):
        shape.triangle(tail, loops[0][(i + 1) % sides], loops[0][i])
    for first, second in zip(loops, loops[1:]):
        shape.join_loops(first, second)
    tip = shape.vertex((0, 0, -0.5))
    for i in range(sides):
        shape.triangle(loops[-1][i], loops[-1][(i + 1) % sides], tip)
    return shape.center()


def spiral_bolt():
    """A solid, tapering corkscrew with a triangular arrow-like nose."""
    shape = Shape()
    loops = []
    segments = 20
    for step in range(segments + 1):
        t = step / segments
        angle = TAU * 1.5 * t
        orbit = 0.13 * math.sin(math.pi * t)
        radius = 0.048 * (0.2 + math.sin(math.pi * t))
        loop = []
        for side in range(4):
            theta = TAU * side / 4 + angle
            loop.append(shape.vertex((orbit * math.cos(angle) + radius * math.cos(theta),
                                      orbit * math.sin(angle) + radius * math.sin(theta),
                                      0.5 - t)))
        loops.append(loop)
    for first, second in zip(loops, loops[1:]):
        shape.join_loops(first, second)
    shape.quad(*reversed(loops[0]))
    shape.quad(*loops[-1])
    return shape.center()


def fractured_orb():
    """Twenty separated, inset crystal plates, each a closed tetrahedron."""
    shape = Shape()
    phi = (1 + math.sqrt(5)) / 2
    vertices = [Vector(v).normalized() for v in
                [(-1, phi, 0), (1, phi, 0), (-1, -phi, 0), (1, -phi, 0),
                 (0, -1, phi), (0, 1, phi), (0, -1, -phi), (0, 1, -phi),
                 (phi, 0, -1), (phi, 0, 1), (-phi, 0, -1), (-phi, 0, 1)]]
    faces = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
             (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
             (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
             (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    for face in faces:
        center = sum((vertices[i] for i in face), Vector()) / 3
        plate = [shape.vertex(center + (vertices[i] - center) * 0.78) for i in face]
        root = shape.vertex(center * 0.48)
        a, b, c = plate
        shape.triangle(a, b, c)
        shape.triangle(a, root, b)
        shape.triangle(b, root, c)
        shape.triangle(c, root, a)
    radius = max(Vector(v).length for v in shape.vertices)
    shape.vertices = [tuple(x * 0.5 / radius for x in v) for v in shape.vertices]
    return shape.center()


def ground_ring(kind):
    """Closed faceted ring sections, with real vertical thickness."""
    shape = Shape()
    loops = []
    sides = 24
    section_sides = 6 if kind == "warped_torus" else 4
    for i in range(sides):
        angle = TAU * i / sides
        loop = []
        for j in range(section_sides):
            theta = TAU * j / section_sides
            if kind == "tapered_ring":
                width = 0.022 + 0.007 * math.cos(4 * angle)
                radius = 0.969 + width * math.cos(theta)
                y = 0.038 * math.sin(theta) * (0.7 + 0.3 * math.cos(4 * angle))
            elif kind == "warped_torus":
                width = 0.10 + 0.025 * math.cos(4 * angle)
                radius = 0.8 + 0.065 * math.cos(4 * angle) + width * math.cos(theta)
                y = 0.11 * math.sin(4 * angle) + width * math.sin(theta)
            else:
                radius, y = [(0.78, -0.035), (0.89, 0.18),
                             (1.0 if i % 2 == 0 else 0.94, -0.01),
                             (0.89, -0.12)][j]
            loop.append(shape.vertex((radius * math.cos(angle), y,
                                      radius * math.sin(angle))))
        loops.append(loop)
    for i, first in enumerate(loops):
        shape.join_loops(first, loops[(i + 1) % sides])
    return shape.center().radial_unit((0, 2))


def flare(kind):
    """Hollow twisted horn / serrated crown, with connected inner wall and lip."""
    shape = Shape()
    loops = []
    # Closed section around the wall: outer throat, shoulder, lip, inner lip,
    # inner shoulder, inner throat. Both the mouth and throat remain open.
    profile = [(0.055, 0.0), (0.33, 0.36), (1.0, 1.0),
               (0.92, 1.0), (0.26, 0.36), (0.025, 0.0)]
    sides = 16
    for ring, (radius, depth) in enumerate(profile):
        loop = []
        for i in range(sides):
            angle = TAU * i / sides
            if kind == "twisted_funnel":
                modulation = 0.86 + 0.14 * math.cos(4 * angle)
                theta = angle + depth * 0.9
                z = -depth
            else:
                modulation = 1.0 if i % 2 == 0 else 0.52
                theta = angle + depth * 0.18
                z = -depth * (1.0 if ring not in (2, 3) or i % 2 == 0 else 0.65)
            loop.append(shape.vertex((radius * modulation * math.cos(theta),
                                      radius * modulation * math.sin(theta), z)))
        loops.append(loop)
    for i, first in enumerate(loops):
        shape.join_loops(first, loops[(i + 1) % len(loops)])
    return shape.radial_unit((0, 1))


def cap_loop(shape, loop):
    """Triangulate a convex end without adding a redundant center vertex."""
    for i in range(1, len(loop) - 1):
        shape.triangle(loop[0], loop[i], loop[i + 1])


def slash_arc():
    """Swept bevelled octagonal crescent, twisted through the XZ swing plane."""
    shape = Shape()
    loops = []
    bevel = [(1, 0.55), (0.70, 1), (-0.70, 1), (-1, 0.55),
             (-1, -0.55), (-0.70, -1), (0.70, -1), (1, -0.55)]
    for station in range(17):
        t = station / 16
        angle = -1.30 + 2.60 * t
        width = 0.025 + 0.22 * math.sin(math.pi * t) ** 0.8
        height = 0.018 + 0.105 * math.sin(math.pi * t)
        twist = -0.55 + 1.10 * t
        loop = []
        for radial, vertical in bevel:
            offset = radial * width * math.cos(twist) - vertical * height * math.sin(twist)
            y = radial * width * math.sin(twist) + vertical * height * math.cos(twist)
            loop.append(shape.vertex(((0.90 + offset) * math.sin(angle), y,
                                      (0.90 + offset) * math.cos(angle))))
        loops.append(loop)
    for first, second in zip(loops, loops[1:]):
        shape.join_loops(first, second)
    cap_loop(shape, loops[0])
    cap_loop(shape, loops[-1])
    shape.center()
    low, high = shape.bounds()
    scale = 2 / max(high[0] - low[0], high[2] - low[2])
    shape.vertices = [tuple(value * scale for value in point) for point in shape.vertices]
    return shape


def impact_dome():
    """Closed, asymmetrically faceted blast dome with deliberate stepped ledges."""
    shape = Shape()
    loops = []
    profile = [(1.0, 0.0), (0.97, 0.18), (0.85, 0.23),
               (0.82, 0.49), (0.58, 0.73), (0.30, 0.90)]
    for row, (radius, height) in enumerate(profile):
        loop = []
        for side in range(16):
            angle = TAU * side / 16
            r = radius * (0.94 + 0.06 * math.cos(3 * angle + row * 0.21))
            y = height + (0 if row == 0 else 0.025 * math.sin(5 * angle + row))
            loop.append(shape.vertex((r * math.cos(angle), y, r * math.sin(angle))))
        loops.append(loop)
    for first, second in zip(loops, loops[1:]):
        shape.join_loops(first, second)
    base = shape.vertex((0, 0, 0))
    top = shape.vertex((0.035, 1, -0.025))
    for side in range(16):
        nxt = (side + 1) % 16
        shape.triangle(base, loops[0][nxt], loops[0][side])
        shape.triangle(top, loops[-1][side], loops[-1][nxt])
    return shape.radial_unit((0, 2))


def flash_star():
    """Eight unequal rays with bevelled shoulders and raised front/back cores."""
    shape = Shape()
    loops = []
    rays = (0.50, 0.31, 0.44, 0.35, 0.43, 0.28, 0.48, 0.32)
    for scale, z in ((0.80, -0.065), (1.0, 0.0), (0.80, 0.065)):
        loop = []
        for side in range(16):
            angle = TAU * side / 16
            radius = rays[side // 2] if side % 2 == 0 else 0.12
            loop.append(shape.vertex((radius * scale * math.cos(angle),
                                      radius * scale * math.sin(angle), z)))
        loops.append(loop)
    for first, second in zip(loops, loops[1:]):
        shape.join_loops(first, second)
    for loop, z in ((loops[0], -0.14), (loops[-1], 0.14)):
        center = shape.vertex((0, 0, z))
        for side in range(16):
            shape.triangle(center, loop[side], loop[(side + 1) % 16])
    shape.center()
    diameter = max((Vector(a) - Vector(b)).length
                   for i, a in enumerate(shape.vertices) for b in shape.vertices[i + 1:])
    shape.vertices = [tuple(value / diameter for value in point) for point in shape.vertices]
    return shape


def trail_tube():
    """Unit-radius hexagonal extrusion: 16 stations, head Z=0, tail Z=-1."""
    shape = Shape()
    loops = []
    for station in range(16):
        loops.append([shape.vertex((math.cos(TAU * side / 6),
                                    math.sin(TAU * side / 6), -station / 15))
                      for side in range(6)])
    for first, second in zip(loops, loops[1:]):
        shape.join_loops(first, second)
    for loop, z in ((loops[0], 0), (loops[-1], -1)):
        center = shape.vertex((0, 0, z))
        for side in range(6):
            shape.triangle(center, loop[side], loop[(side + 1) % 6])
    return shape


def rune_disc():
    """Broken ground rune: eight closed ring sectors and eight angular strokes."""
    shape = Shape()
    for sector in range(8):
        loops = []
        for station in range(4):
            angle = TAU * (sector + 0.10 + 0.80 * station / 3) / 8
            loop = [shape.vertex((radius * math.cos(angle), y, radius * math.sin(angle)))
                    for radius, y in ((0.83, 0), (1, 0), (1, 0.055), (0.83, 0.055))]
            loops.append(loop)
        for first, second in zip(loops, loops[1:]):
            shape.join_loops(first, second)
        cap_loop(shape, loops[0])
        cap_loop(shape, loops[-1])
        angle = TAU * (sector + 0.5) / 8
        stroke = []
        for radius in (0.43, 0.74):
            stroke.append([shape.vertex((radius * math.cos(angle) - offset * math.sin(angle),
                                         y, radius * math.sin(angle) + offset * math.cos(angle)))
                           for offset, y in ((-0.035, 0), (0.035, 0),
                                             (0.035, 0.07), (-0.035, 0.07))])
        shape.join_loops(*stroke)
        cap_loop(shape, stroke[0])
        cap_loop(shape, stroke[1])
    return shape.radial_unit((0, 2))


def shapes():
    return {
        "crystal_shard": spear(6, [(0.23, 0.18, 0, 0.72), (-0.12, 0.15, 0.15, 0.72)]),
        "energy_spike": spear(8, [(0.19, 0.23, 0, 1), (-0.08, 0.12, 0, 1)], star=True),
        "spiral_bolt": spiral_bolt(),
        "fractured_orb": fractured_orb(),
        "tapered_ring": ground_ring("tapered_ring"),
        "warped_torus": ground_ring("warped_torus"),
        "radial_shell": ground_ring("radial_shell"),
        "twisted_funnel": flare("twisted_funnel"),
        "muzzle_burst": flare("muzzle_burst"),
        "sharp_splinter": spear(3, [(0.15, 0.14, 0.2, 0.58), (-0.12, 0.09, 0.5, 0.58)]),
        "elongated_streak": spear(4, [(0.27, 0.045, 0, 0.48), (-0.28, 0.027, 0, 0.48)]),
        "diamond_ember": spear(4, [(0.06, 0.33, 0, 0.75), (-0.08, 0.27, 0, 0.75)]),
        "slash_arc": slash_arc(),
        "impact_dome": impact_dome(),
        "flash_star": flash_star(),
        "trail_tube": trail_tube(),
        "rune_disc": rune_disc(),
    }


def atlas_uv(mesh):
    """Isometric per-triangle islands in a padded grid; no overlap or collapsed UVs.

    A common scale preserves texel density across every facet of this mesh.
    Keeping the longest edge horizontal bounds every island inside its cell.
    """
    uv_layer = mesh.uv_layers.new(name="UVMap")
    triangles = []
    longest = 0.0
    for polygon in mesh.polygons:
        loops = list(polygon.loop_indices)
        points = [mesh.vertices[mesh.loops[i].vertex_index].co for i in loops]
        edges = [(points[(i + 1) % 3] - points[i]).length for i in range(3)]
        first = edges.index(max(edges))
        order = [first, (first + 1) % 3, (first + 2) % 3]
        a, b, c = [points[i] for i in order]
        length = (b - a).length
        direction = (b - a) / length
        x = (c - a).dot(direction)
        y = (c - a).cross(direction).length
        triangles.append((loops, order, [(0, 0), (length, 0), (x, y)]))
        longest = max(longest, length)
    grid = math.ceil(math.sqrt(len(triangles)))
    margin = 0.08
    scale = (1 - 2 * margin) / (grid * longest)
    for index, (loops, order, coordinates) in enumerate(triangles):
        origin = ((index % grid + margin) / grid, (index // grid + margin) / grid)
        for corner, coordinate in zip(order, coordinates):
            uv_layer.data[loops[corner]].uv = (origin[0] + coordinate[0] * scale,
                                              origin[1] + coordinate[1] * scale)


def tube_uv(mesh):
    """glTF UV: U=circumference, V=head-to-tail; caps have planar islands.

    glTF flips Blender's V, so author Blender V=1-longitudinal here. Determine
    the seam from corner positions, after normal recalculation has fixed winding.
    """
    layer = mesh.uv_layers.new(name="UVMap")
    for polygon in mesh.polygons:
        loops = list(polygon.loop_indices)
        # Blender (x,y,z) -> Godot (x,z,-y).
        points = [(mesh.vertices[mesh.loops[index].vertex_index].co.x,
                   mesh.vertices[mesh.loops[index].vertex_index].co.z,
                   -mesh.vertices[mesh.loops[index].vertex_index].co.y) for index in loops]
        if max(p[2] for p in points) - min(p[2] for p in points) < 1e-7:
            for index, (x, y, _) in zip(loops, points):
                layer.data[index].uv = (0.5 + 0.45 * x, 0.5 + 0.45 * y)
        else:
            sides = [round(math.atan2(y, x) / TAU * 6) % 6 for x, y, _ in points]
            seam = max(sides) - min(sides) > 3
            for index, side, point in zip(loops, sides, points):
                layer.data[index].uv = (1.0 if seam and side == 0 else side / 6, 1 + point[2])


def inspect_tube(positions, uvs, indices):
    """Validate the deformation contract against the actual exported buffers."""
    stations = sorted({round(-p[2], 7) for p in positions})
    if len(stations) != 16 or any(abs(t - i / 15) > 1e-6 for i, t in enumerate(stations)):
        raise ValueError("Trail tube must retain all 16 longitudinal stations")
    wall_faces = cap_faces = 0
    for start in range(0, len(indices), 3):
        corners = indices[start:start + 3]
        if max(positions[i][2] for i in corners) - min(positions[i][2] for i in corners) < 1e-7:
            cap_faces += 1
            continue
        wall_faces += 1
        if max(uvs[i][0] for i in corners) - min(uvs[i][0] for i in corners) > 1 / 6 + 1e-6:
            raise ValueError("Trail wall UV crosses the circumference seam")
        for i in corners:
            x, y, z = positions[i]
            u, v = uvs[i]
            if (abs(math.hypot(x, y) - 1) > 1e-6 or abs(v + z) > 1e-6 or
                    abs(x - math.cos(TAU * u)) > 1e-6 or abs(y - math.sin(TAU * u)) > 1e-6):
                raise ValueError("Trail wall UV/position convention changed")
    if wall_faces != 180 or cap_faces != 12:
        raise ValueError("Trail extrusion/cap topology differs from contract")
    for t in stations:
        ring = {(round(p[0], 6), round(p[1], 6)) for p in positions
                if abs(-p[2] - t) < 1e-6 and math.hypot(p[0], p[1]) > 0.5}
        if len(ring) != 6:
            raise ValueError("Trail station does not have six perimeter vertices")
    return {"longitudinal_stations": len(stations), "station_z": [-t for t in stations],
            "cross_section_radius": 1.0, "cross_section_sides": 6,
            "head_center": [0, 0, 0], "tail_center": [0, 0, -1],
            "source_positions": [list(p) for p in sorted(set(positions))],
            "wall_triangles": wall_faces, "cap_triangles": cap_faces,
            "uv": "glTF/Godot wall U=atan2(Y,X)/tau modulo 1, seam duplicated at U=0/1; V=-Z (head 0, tail 1)",
            "cap_uv": "Separate planar mapping U=0.5+0.45*X, V=0.5-0.45*Y; overlaps wall atlas intentionally",
            "deformation": "Use clamp(-VERTEX.z,0,1)*15 to index 16 path points, including cap centers; cap UV.y is not longitudinal"}


def validate_triangles(positions, uvs, indices, normals=None):
    if not positions or not indices or len(indices) % 3:
        raise ValueError("Empty or incomplete triangle mesh")
    if len(indices) // 3 > TRIANGLE_BUDGET:
        raise ValueError("Triangle budget exceeded")
    if len(positions) != len(uvs):
        raise ValueError("UV accessor count differs from positions")
    if not all(math.isfinite(x) for p in positions for x in p):
        raise ValueError("Nonfinite position")
    if not all(math.isfinite(x) and 0 <= x <= 1 for uv in uvs for x in uv):
        raise ValueError("Nonfinite or out-of-range UV")
    if any(i < 0 or i >= len(positions) for i in indices):
        raise ValueError("Index out of bounds")
    if normals is not None:
        if len(normals) != len(positions):
            raise ValueError("Normal accessor count differs from positions")
        if not all(all(math.isfinite(x) for x in n) and
                   abs(Vector(n).length - 1) < 0.0001 for n in normals):
            raise ValueError("Nonfinite or non-unit normal")
    min_area = math.inf
    min_uv_area = math.inf
    for start in range(0, len(indices), 3):
        a, b, c = (Vector(positions[i]) for i in indices[start:start + 3])
        area = (b - a).cross(c - a).length * 0.5
        u, v, w = (uvs[i] for i in indices[start:start + 3])
        uv_area = abs((v[0] - u[0]) * (w[1] - u[1]) -
                      (v[1] - u[1]) * (w[0] - u[0])) * 0.5
        if not math.isfinite(area) or area <= 1e-12:
            raise ValueError(f"Zero-area face {start // 3}")
        if not math.isfinite(uv_area) or uv_area <= 1e-12:
            raise ValueError(f"Degenerate UV triangle {start // 3}")
        min_area = min(min_area, area)
        min_uv_area = min(min_uv_area, uv_area)
    return {"finite_positions": True, "finite_unit_normals": normals is not None,
            "zero_area_faces": 0, "uv_triangles_checked": len(indices) // 3,
            "degenerate_uv_triangles": 0, "uv_in_unit_square": True,
            "minimum_triangle_area": min_area, "minimum_uv_triangle_area": min_uv_area}


def create_mesh(asset_id, shape, material):
    # Inverse of Blender glTF Y-up conversion: (x, y, z) -> (x, z, -y).
    mesh = bpy.data.meshes.new(asset_id)
    mesh.from_pydata([(x, -z, y) for x, y, z in shape.vertices], [], shape.faces)
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    if any(not edge.is_manifold for edge in bm.edges):
        raise ValueError(f"{asset_id}: unexpected open/nonmanifold edge")
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    mesh.materials.append(material)
    if asset_id == "trail_tube":
        tube_uv(mesh)
    else:
        atlas_uv(mesh)
    obj = bpy.data.objects.new(asset_id, mesh)
    bpy.context.collection.objects.link(obj)
    positions, uvs, normals = [], [], []
    for polygon in mesh.polygons:
        for loop in polygon.loop_indices:
            positions.append(tuple(mesh.vertices[mesh.loops[loop].vertex_index].co))
            uvs.append(tuple(mesh.uv_layers.active.data[loop].uv))
            normals.append(tuple(polygon.normal))
    validate_triangles(positions, uvs, list(range(len(positions))), normals)
    return obj


def read_glb(path):
    raw = path.read_bytes()
    magic, version, length = struct.unpack_from("<4sII", raw)
    if magic != b"glTF" or version != 2 or length != len(raw):
        raise ValueError("Invalid GLB header")
    document = None
    binary = None
    cursor = 12
    while cursor < length:
        size, kind = struct.unpack_from("<II", raw, cursor)
        cursor += 8
        chunk = raw[cursor:cursor + size]
        if len(chunk) != size:
            raise ValueError("Truncated GLB chunk")
        if kind == 0x4E4F534A:
            document = json.loads(chunk)
        elif kind == 0x004E4942:
            binary = chunk
        cursor += size
    if document is None or binary is None or cursor != length:
        raise ValueError("Missing GLB chunks")
    if len(document["buffers"]) != 1 or "uri" in document["buffers"][0]:
        raise ValueError("External or multiple buffers")
    return document, binary, raw


def accessor_values(document, binary, index):
    accessor = document["accessors"][index]
    if "sparse" in accessor or accessor.get("normalized", False):
        raise ValueError("Unexpected encoded accessor")
    view = document["bufferViews"][accessor["bufferView"]]
    if view.get("buffer", 0) != 0:
        raise ValueError("Unexpected buffer index")
    formats = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
    components = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
    fmt = "<" + formats[accessor["componentType"]] * components[accessor["type"]]
    size = struct.calcsize(fmt)
    stride = view.get("byteStride", size)
    relative = accessor.get("byteOffset", 0)
    if relative + (accessor["count"] - 1) * stride + size > view["byteLength"]:
        raise ValueError("Accessor exceeds buffer view")
    offset = view.get("byteOffset", 0) + relative
    return [struct.unpack_from(fmt, binary, offset + i * stride)
            for i in range(accessor["count"])]


def inspect_export(path, asset_id, shape):
    document, binary, raw = read_glb(path)
    if len(document.get("nodes", [])) != 1 or len(document.get("meshes", [])) != 1:
        raise ValueError(f"{asset_id}: expected exactly one mesh node")
    node = document["nodes"][0]
    identity = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
    for key, expected in [("matrix", identity), ("translation", [0, 0, 0]),
                          ("rotation", [0, 0, 0, 1]), ("scale", [1, 1, 1])]:
        if any(abs(a - b) > 1e-7 for a, b in zip(node.get(key, expected), expected)):
            raise ValueError(f"{asset_id}: nonidentity {key}")
    if node.get("mesh") != 0 or node.get("children"):
        raise ValueError("Unexpected hierarchy")
    primitives = document["meshes"][0]["primitives"]
    if len(primitives) != 1 or primitives[0].get("mode", 4) != 4:
        raise ValueError("Expected one triangle surface")
    primitive = primitives[0]
    attributes = primitive["attributes"]
    positions = accessor_values(document, binary, attributes["POSITION"])
    normals = accessor_values(document, binary, attributes["NORMAL"])
    uvs = accessor_values(document, binary, attributes["TEXCOORD_0"])
    indices = [value[0] for value in accessor_values(document, binary, primitive["indices"])]
    validation = validate_triangles(positions, uvs, indices, normals)
    measured = bounds(positions)
    authored = shape.bounds()
    if any(abs(a - b) > 1e-6 for row, expected in zip(measured, authored)
           for a, b in zip(row, expected)):
        raise ValueError(f"{asset_id}: exported axes/bounds differ from authored Godot frame")
    edges = {}
    for start in range(0, len(indices), 3):
        triangle = [tuple(round(v, 6) for v in positions[i]) for i in indices[start:start + 3]]
        for a, b in zip(triangle, triangle[1:] + triangle[:1]):
            key = tuple(sorted((a, b)))
            edges[key] = edges.get(key, 0) + 1
    if any(count != 2 for count in edges.values()):
        raise ValueError(f"{asset_id}: exported position-welded topology is not closed")
    validation["closed_position_welded_edges"] = len(edges)
    contract = {}
    if len(indices) // 3 != len(shape.faces):
        raise ValueError("Exporter changed triangle count")
    low, high = measured
    dimensions = [high[i] - low[i] for i in range(3)]
    if asset_id in ("twisted_funnel", "muzzle_burst"):
        radius = max(math.hypot(p[0], p[1]) for p in positions)
        if abs(low[2] + 1) > 1e-6 or abs(high[2]) > 1e-6 or abs(radius - 1) > 1e-6:
            raise ValueError("Flare anchor, length or radius differs from contract")
        origin = "throat center at origin; mouth at -Z"
    elif asset_id == "trail_tube":
        contract = inspect_tube(positions, uvs, indices)
        origin = "head center at origin; tail center at (0,0,-1); unit XY circumradius"
    elif asset_id in ("impact_dome", "rune_disc"):
        radius = max(math.hypot(p[0], p[2]) for p in positions)
        height = 1.0 if asset_id == "impact_dome" else 0.07
        if abs(low[1]) > 1e-6 or abs(high[1] - height) > 1e-6 or abs(radius - 1) > 1e-6:
            raise ValueError("Ground anchor, height or radius differs from contract")
        origin = "ground center at origin; all geometry at Y>=0; unit XZ circumradius"
        contract = {"ground_y": 0, "height": height, "radius": radius, "plane": "XZ"}
    else:
        if any(abs(low[i] + high[i]) > 1e-6 for i in range(3)):
            raise ValueError("Centered mesh has an offset AABB")
        origin = "AABB center at origin"
        if asset_id in ("tapered_ring", "warped_torus", "radial_shell"):
            radius = max(math.hypot(p[0], p[2]) for p in positions)
            if abs(radius - 1) > 1e-6:
                raise ValueError("Ground ring radius differs from contract")
        elif asset_id == "slash_arc":
            if abs(max(dimensions[0], dimensions[2]) - 2) > 1e-6:
                raise ValueError("Slash arc must span two meters in XZ")
            contract = {"swing_plane": "XZ", "span": 2.0, "section": "closed bevelled octagon"}
        elif asset_id == "flash_star":
            diameter = max((Vector(a) - Vector(b)).length
                           for i, a in enumerate(positions) for b in positions[i + 1:])
            if abs(diameter - 1) > 1e-6:
                raise ValueError("Flash star maximum diameter differs from contract")
            contract = {"rays": 8, "maximum_diameter": diameter, "principal_plane": "XY"}
        elif asset_id == "fractured_orb":
            if abs(max(Vector(p).length for p in positions) - 0.5) > 1e-6:
                raise ValueError("Orb radius differs from contract")
        elif abs(dimensions[2] - 1) > 1e-6 or abs(max(dimensions) - 1) > 1e-6:
            raise ValueError("Centered projectile length differs from contract")
    return {"id": asset_id, "file": path.name, "sha256": hashlib.sha256(raw).hexdigest(),
            "bytes": len(raw), "bounds": {"min": low, "max": high, "size": dimensions},
            "triangles": len(indices) // 3, "vertices": len(positions),
            "source_vertices": len(shape.vertices), "surfaces": 1, "mesh_nodes": 1,
            "node_transform_identity": True, "origin": origin, "contract": contract,
            "uv_layout": ("Continuous circumferential/longitudinal wall with separate planar caps"
                          if asset_id == "trail_tube" else "Padded nonoverlapping isometric triangle atlas"),
            "validation": validation}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/vfx/enemy_meshes")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    args.output.mkdir(parents=True, exist_ok=True)
    random.seed(SEED)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0
    bpy.context.scene.render.fps = 60
    material = bpy.data.materials.new("EnemyVFX_Neutral")
    material.diffuse_color = (0.8, 0.8, 0.8, 1)
    bsdf = material.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.8, 0.8, 0.8, 1)
    bsdf.inputs["Roughness"].default_value = 0.75
    records = []
    for asset_id, shape in shapes().items():
        obj = create_mesh(asset_id, shape, material)
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        path = args.output / f"{asset_id}.glb"
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB",
                                  use_selection=True, export_yup=True,
                                  export_materials="EXPORT", export_normals=True,
                                  export_texcoords=True, export_animations=False,
                                  export_skins=False, export_cameras=False,
                                  export_lights=False)
        record = inspect_export(path, asset_id, shape)
        records.append(record)
        print(f"ENEMY_MESH_OK {asset_id}: {record['triangles']} triangles, "
              f"{record['vertices']} exported vertices, bounds={record['bounds']}", flush=True)
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(mesh)
    manifest = {
        "schema_version": 2, "generator": "tools/prepare_enemy_vfx.py",
        "tool_version": TOOL_VERSION, "blender_version": bpy.app.version_string,
        "seed": SEED, "units": "meters", "license": "CC-BY-NC-SA-4.0",
        "provenance": "Original procedural geometry; no third-party inputs",
        "axes": {"exported_up": "+Y", "exported_forward": "-Z",
                 "ground_ring_plane": "XZ", "blender_forward": "+Y",
                 "blender_up": "+Z", "vertex_conversion": "Godot (x,y,z) -> Blender (x,-z,y)"},
        "triangle_budget_per_mesh": TRIANGLE_BUDGET,
        "shading": "Flat normals; one neutral material for runtime override; no textures",
        "uv_layout": "Per-asset uv_layout and contract fields are authoritative; trail_tube uses continuous wall UVs",
        "assets": records,
    }
    (args.output / "enemy_meshes.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    (args.output / "LICENSE.txt").write_text(
        'Copyright (c) 2026 Harry Giunta - "Ghost of the Warband" (IRONWOOD).\n'
        'Source: https://github.com/harryvgiunta/ghost-of-the-warband\n\n'
        'These seventeen shared combat VFX meshes and their asset metadata are original\n'
        'procedural works authored in Blender by tools/prepare_enemy_vfx.py. No\n'
        'downloaded meshes, textures, source packs or other third-party inputs are used.\n\n'
        'Licensed under Creative Commons Attribution-NonCommercial-ShareAlike 4.0\n'
        'International (CC BY-NC-SA 4.0), under section 3 of the repository LICENSE.md.\n'
        'Credit the project and author, indicate modifications, use noncommercially,\n'
        'and distribute adaptations under the same license or a compatible license.\n'
        'Deed: https://creativecommons.org/licenses/by-nc-sa/4.0/\n'
        'Legal code: https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode\n\n'
        'The generator source in tools/ remains governed by the code license in\n'
        'section 2 of LICENSE.md (PolyForm Noncommercial 1.0.0), not the asset license.\n',
        encoding="utf-8")
    print(f"ENEMY_MESH_LIBRARY_READY: {len(records)} validated GLBs; "
          f"{sum(r['triangles'] for r in records)} total triangles; "
          f"{sum(r['bytes'] for r in records)} GLB bytes", flush=True)


if __name__ == "__main__":
    main()
