"""Compact cave derivatives of the five authored arenas, with real rock tunnels.

Called only after the source arena has exported: Blender's scene is replaced by
Arena's constructor, so no Blender datablock may survive the initial snapshot.
All coordinates below are final metres in Blender's Z-up frame. Geometry and
metric UVs are rebuilt, never implemented by scaling the exported scene root.
"""
from __future__ import annotations

import math
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

import arena_mesh
from arena_mesh import Arena, ROOT, Surface, godot


COMPACT_SCALE = 0.9

# start, end, clear width, maximum lateral shell thickness. The 7.2 m compact
# causeways require narrow rock feet; their vaults still have 1.2 m crowns.
# Terrace tunnels sit entirely on the middle flats, not on either ramp pair.
_TUNNELS = {
    "open_bowl": (
        ((-16.2, -5, 0), (-16.2, 5, 0), 7.4, 1.8),
        ((16.2, -5, 0), (16.2, 5, 0), 7.4, 1.8),
    ),
    "ring": (
        ((-20, -15, 0), (-10, -15, 0), 7.0, 1.6),
        ((-20, 15, 0), (-10, 15, 0), 7.0, 1.6),
    ),
    "twin_islands": (
        ((-5, -15.3, 0), (5, -15.3, 0), 6.5, 0.32),
        ((-5, 15.3, 0), (5, 15.3, 0), 6.5, 0.32),
    ),
    "terraces": (
        ((-5, -16.2, 0), (5, -16.2, 0), 7.0, 0.65),
        ((-5, 16.2, 0), (5, 16.2, 0), 7.0, 0.65),
    ),
    "crossroads": (
        ((-21, 0, 0), (-11, 0, 0), 7.0, 1.2),
        ((11, 0, 0), (21, 0, 0), 7.0, 1.2),
    ),
}

# Preserve the new forest boulders but move the few conflicting ones into
# adjoining flat pockets. Offsets are final compact metres, not object scales.
_COVER_OFFSETS = {
    "open_bowl": {"CoverInteriorBoulder2": (-3.6, 3.7, 0),
                  "CoverInteriorBoulder3": (3.5, 2.9, 0)},
    "ring": {"CoverAnnularOutcrop1": (0, -5.6, 0)},
    "crossroads": {"CoverWingCluster6": (-3.3, -2.1, 0),
                   "CoverWingCluster7": (5.4, 0.45, 0)},
}


def _scaled(point):
    return tuple(float(value) * COMPACT_SCALE for value in point)


def _surface(vertices, faces, offset=(0, 0, 0)):
    surface = Surface()
    surface.vertices = [tuple(float(value) * COMPACT_SCALE + shift
                              for value, shift in zip(point, offset))
                        for point in vertices]
    surface.faces = faces
    surface.lookup = {tuple(round(value, 7) for value in point): index
                      for index, point in enumerate(surface.vertices)}
    return surface


def _snapshot(arena):
    """Copy only ordinary Python values before resetting Blender's scene."""
    meshes = []
    for record in arena.mesh_records:
        obj = bpy.data.objects[record["name"]]
        is_floor = obj.name.startswith("Floor")
        # Keep the authored floor coordinates, rather than a float32 round trip,
        # so markers and the analytic terrace elevations remain on that floor.
        if is_floor:
            vertices = [tuple(point) for point in arena.floor.vertices]
            faces = [tuple(face) for face in arena.floor.faces]
        else:
            vertices = [tuple(vertex.co) for vertex in obj.data.vertices]
            faces = [tuple(face.vertices) for face in obj.data.polygons]
        meshes.append((record["name"], vertices, faces, is_floor,
                       record["closed_solid"]))
    return {
        "name": arena.name,
        "seed": arena.seed,
        "meshes": meshes,
        "markers": {name: _scaled((point[0], -point[2], point[1]))
                    for name, point in arena.markers.items()},
        "nav": [_scaled(point) for point in arena.nav],
        "boundary": [_scaled(point) for point in arena.boundary],
        "dressing": [_scaled(point) for point in arena.dressing],
    }


def _frame(start, end):
    origin = Vector(start)
    direction = Vector(end) - origin
    length = direction.length
    forward = direction / length
    lateral = Vector((-forward.y, forward.x, 0))
    return origin, forward, lateral, length


def _tunnel(arena, name, start, end, width, thickness, phase):
    """One closed U-section rock solid, with open mouths and no floor slab.

    Both rock feet penetrate the existing floor by 0.24 m. The full passage
    width is clear through 6.2 m; faceted haunches rise to a 7.3 m crown. The
    longitudinal strata vary only outwards/upwards, never into that envelope.
    Mouth caps close the rock thickness, not the traversable opening.
    """
    origin, forward, lateral, length = _frame(start, end)
    half = width * 0.5
    profile = ((-1, -0.24), (-1, 1.5), (-1, 3.8), (-1, 6.2),
               (-0.72, 6.8), (-0.35, 7.15), (0, 7.3),
               (0.35, 7.15), (0.72, 6.8), (1, 6.2),
               (1, 3.8), (1, 1.5), (1, -0.24))
    inner, outer = [], []
    for section, fraction in enumerate((0, 0.16, 0.37, 0.61, 0.83, 1)):
        inside, outside = [], []
        for index, (across, height) in enumerate(profile):
            wave = math.sin(phase + section * 1.73 + index * 1.19)
            fracture = 0.5 + 0.5 * wave
            # Maximum exterior width is explicit, including every fracture.
            # This is important on the narrow northern/southern causeways.
            inner_x = across * (half + 0.025 * fracture)
            outer_x = across * (half + thickness * (0.78 + 0.22 * fracture))
            buried = height < 0
            inner_z = height if buried else height + 0.10 * fracture
            crown = 1.2 * max(0.0, height / 7.3) ** 2
            outer_z = height if buried else height + crown + 0.60 * fracture
            base = origin + forward * (fraction * length)
            inside.append(tuple(base + lateral * inner_x + Vector((0, 0, inner_z))))
            outside.append(tuple(base + lateral * outer_x + Vector((0, 0, outer_z))))
        inner.append(inside)
        outer.append(outside)

    surface = Surface()
    for row in range(len(inner) - 1):
        for index in range(len(profile) - 1):
            surface.quad(inner[row][index], inner[row + 1][index],
                         inner[row + 1][index + 1], inner[row][index + 1])
            surface.quad(outer[row][index + 1], outer[row + 1][index + 1],
                         outer[row + 1][index], outer[row][index])
        # Only the buried undersides of the two feet: no hidden walk surface.
        for index in (0, len(profile) - 1):
            surface.quad(inner[row][index], outer[row][index],
                         outer[row + 1][index], inner[row + 1][index])
    for row in (0, len(inner) - 1):
        for index in range(len(profile) - 1):
            surface.quad(inner[row][index], inner[row][index + 1],
                         outer[row][index + 1], outer[row][index])
    arena.mesh(name, surface, closed=True)
    return {"start": godot(start), "end": godot(end),
            "width_m": width, "height_m": 7.3}


def _validate_tunnels(cave, tunnels):
    """Reject unsupported shells or blocked ranked-capsule passage lanes."""
    floor = BVHTree.FromPolygons(cave.floor.vertices, cave.floor.faces,
                                all_triangles=True)
    obstacles = [BVHTree.FromPolygons(
        [vertex.co for vertex in obj.data.vertices],
        [tuple(face.vertices) for face in obj.data.polygons], all_triangles=True)
        for obj in bpy.context.scene.objects
        if obj.type == "MESH" and not obj.name.startswith("Floor")]
    floor_probes = capsule_probes = 0
    for start, end, width, thickness in tunnels:
        origin, forward, lateral, length = _frame(start, end)
        half = width * 0.5
        extent = half + thickness
        along_steps = math.ceil(length / 0.5)
        across_steps = math.ceil(2 * extent / 0.5)
        for along in range(along_steps + 1):
            center = origin + forward * (length * along / along_steps)
            # Include shell feet and the entire open passage. An analytic flat
            # check catches a misplaced terrace vault, not just a missing floor.
            for across in range(across_steps + 1):
                point = center + lateral * (-extent + 2 * extent * across / across_steps)
                hit, normal, _, _ = floor.ray_cast(point + Vector((0, 0, 30)),
                                                  Vector((0, 0, -1)), 60)
                if hit is None or abs(hit.z - point.z) > 0.001 or normal.z < 0.9999:
                    raise ValueError(f"{cave.name}: tunnel leaves flat authored floor at {tuple(point)}")
                floor_probes += 1
            # Three lanes fit the 1.05 m radius / 4.575 m high ranked capsule.
            # Slightly lifted sphere centers avoid numerically touching ground;
            # the top sphere is conservative (4.6 m rather than 4.575 m).
            for across in (-half + 1.15, 0, half - 1.15):
                for height in (1.075, 2.3, 3.55):
                    point = center + lateral * across + Vector((0, 0, height))
                    if any(tree.find_nearest(point, 1.05)[0] is not None for tree in obstacles):
                        raise ValueError(f"{cave.name}: tunnel capsule lane obstructed at {tuple(point)}")
                    capsule_probes += 1
    return {"flat_floor_probes": floor_probes, "capsule_clearance_probes": capsule_probes,
            "capsule_radius_m": 1.05, "capsule_height_m": 4.575}


def _scaled_layout(layout):
    def dimensions(value):
        if isinstance(value, (list, tuple)):
            return [dimensions(item) for item in value]
        return round(value * COMPACT_SCALE, 6)

    # Gameplay safety envelopes do not shrink with the geometry. Everything
    # else carrying metric dimensions describes the actual compact asset.
    fixed = {"reward_clear_radius_m", "entry_clear_line_m"}
    coordinates = {"island_centers", "bridge_centers_godot_z"}
    return {key: dimensions(value) if key not in fixed and
            (key.endswith("_m") or key in coordinates) else value
            for key, value in layout.items()}


def build_variant(arena, layout):
    snapshot = _snapshot(arena)
    original = snapshot["name"]
    tunnels = _TUNNELS[original]
    offsets = _COVER_OFFSETS.get(original, {})
    cave = Arena(f"cave_{original}", snapshot["seed"])
    for name, vertices, faces, is_floor, closed in snapshot["meshes"]:
        cave.mesh(name, _surface(vertices, faces, offsets.get(name, (0, 0, 0))),
                  floor=is_floor, closed=closed)
    for name, position in snapshot["markers"].items():
        cave.marker(name, position)
    cave.nav = snapshot["nav"]
    cave.boundary = snapshot["boundary"]
    cave.dressing = snapshot["dressing"]

    records, probes = [], []
    for index, (start, end, width, thickness) in enumerate(tunnels):
        records.append(_tunnel(cave, f"TunnelFracturedPassage{index}", start, end,
                               width, thickness, snapshot["seed"] * 0.01 + index * 2.37))
        probes.extend((start, tuple((a + b) * 0.5 for a, b in zip(start, end)), end))
    # Pursuit regressions use the original first/last probes as their endpoints.
    cave.nav[-1:-1] = probes
    compact = _scaled_layout(layout)
    compact.update({"source_shape": original, "compact_scale": COMPACT_SCALE,
                    "tunnels": records, "tunnel_min_full_width_headroom_m": 6.2,
                    "cover_relocations": [{"mesh": name, "offset_godot_m": godot(offset)}
                                          for name, offset in offsets.items()],
                    "tunnel_placement_evidence": _validate_tunnels(cave, tunnels)})
    cave.finish(compact, sources=[Path(arena_mesh.__file__), Path(__file__),
                                 ROOT / f"tools/arena_{original}.py"], cave_variant=False)
