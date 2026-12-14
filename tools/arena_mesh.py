"""Shared deterministic Blender authoring, metric UVs and GLB validation for arenas.
Run a shape script with Blender --background --python-exit-code 1 --python tools/arena_<id>.py.
All authoring coordinates are meters, Blender Z-up; JSON uses glTF/Godot Y-up.
"""
from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path
import random
import struct

import bpy
import bmesh
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "assets/world/arenas"
DENSITY = 0.25
K = math.sqrt(2.0) - 1.0


def godot(p):
    return [round(p[0], 6), round(p[2], 6), round(-p[1], 6)]


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def octagon(radius, center=(0, 0), y_scale=1.0, subdivisions=1):
    corners = [(radius, -K * radius), (radius, K * radius),
               (K * radius, radius), (-K * radius, radius),
               (-radius, K * radius), (-radius, -K * radius),
               (-K * radius, -radius), (K * radius, -radius)]
    return [(center[0] + a[0] + (b[0] - a[0]) * j / subdivisions,
             center[1] + (a[1] + (b[1] - a[1]) * j / subdivisions) * y_scale)
            for a, b in zip(corners, corners[1:] + corners[:1])
            for j in range(subdivisions)]


def inside(p, polygon):
    x, y = p
    hit = False
    for a, b in zip(polygon, polygon[1:] + polygon[:1]):
        if (a[1] > y) != (b[1] > y):
            if x < a[0] + (y - a[1]) * (b[0] - a[0]) / (b[1] - a[1]):
                hit = not hit
    return hit


def densify(polygon, spacing=1.5):
    result = []
    for a, b in zip(polygon, polygon[1:] + polygon[:1]):
        n = max(1, math.ceil(math.dist(a, b) / spacing))
        result.extend((a[0] + (b[0] - a[0]) * j / n,
                       a[1] + (b[1] - a[1]) * j / n) for j in range(n))
    return result


class Surface:
    """Welded indexed triangles; all positions are authored, never runtime primitives."""
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.lookup = {}

    def vertex(self, p):
        key = tuple(round(float(v), 7) for v in p)
        if key not in self.lookup:
            self.lookup[key] = len(self.vertices)
            self.vertices.append(key)
        return self.lookup[key]

    def triangle(self, a, b, c):
        if (Vector(b) - Vector(a)).cross(Vector(c) - Vector(a)).length < 1e-8:
            return
        self.faces.append(tuple(self.vertex(p) for p in (a, b, c)))

    def quad(self, a, b, c, d):
        self.triangle(a, b, c)
        self.triangle(a, c, d)


def planar_union(polygons, keep, spacing=2.0):
    """Constrained planar arrangement, filtered once: unions and holes never overlap."""
    points, edges = [], []
    for poly in polygons:
        poly = densify(poly)
        base = len(points)
        points.extend(Vector(p) for p in poly)
        edges.extend((base + i, base + (i + 1) % len(poly)) for i in range(len(poly)))
    lo = [min(p[d] for p in points) for d in range(2)]
    hi = [max(p[d] for p in points) for d in range(2)]
    for ix in range(math.floor(lo[0] / spacing), math.ceil(hi[0] / spacing) + 1):
        for iy in range(math.floor(lo[1] / spacing), math.ceil(hi[1] / spacing) + 1):
            p = (ix * spacing, iy * spacing)
            if keep(p):
                points.append(Vector(p))
    verts, _, faces, *_ = delaunay_2d_cdt(points, edges, [], 0, 1e-5)
    surface = Surface()
    for face in faces:
        if len(face) != 3:
            raise ValueError("CDT must return triangles")
        tri = [verts[i] for i in face]
        # CDT returns float32 positions; subdivided straight constraints can form
        # micron-wide collinear slivers whose winding flips during glTF conversion.
        # These are not terrain features: discard below a 0.1mm geometric altitude.
        area2 = abs((tri[1].x - tri[0].x) * (tri[2].y - tri[0].y)
                    - (tri[1].y - tri[0].y) * (tri[2].x - tri[0].x))
        longest = max((tri[i] - tri[(i + 1) % 3]).length for i in range(3))
        if area2 <= longest * 0.0001:
            continue
        center = (sum(p.x for p in tri) / 3, sum(p.y for p in tri) / 3)
        if keep(center):
            a, b, c = [(p.x, p.y, 0.0) for p in tri]
            if (Vector(b) - Vector(a)).cross(Vector(c) - Vector(a)).z < 0:
                b, c = c, b
            surface.triangle(a, b, c)
    return surface


def boundary_loops(surface):
    edges = {}
    for f in surface.faces:
        for a, b in zip(f, f[1:] + f[:1]):
            key = tuple(sorted((a, b)))
            if key in edges:
                del edges[key]
            else:
                edges[key] = (a, b)
    outgoing = {a: b for a, b in edges.values()}
    if len(outgoing) != len(edges):
        raise ValueError("Non-manifold floor boundary")
    loops = []
    while outgoing:
        first = next(iter(outgoing))
        indices = [first]
        current = outgoing.pop(first)
        while current != first:
            indices.append(current)
            current = outgoing.pop(current)
        loops.append([surface.vertices[i] for i in indices])
    return loops


def components(surface):
    parent = list(range(len(surface.faces)))
    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    seen = {}
    for fi, face in enumerate(surface.faces):
        for a, b in zip(face, face[1:] + face[:1]):
            edge = tuple(sorted((a, b)))
            if edge in seen:
                parent[root(fi)] = root(seen[edge])
            else:
                seen[edge] = fi
    return len({root(i) for i in range(len(parent))})


def material(name, stem):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = 0.88
    for suffix, color in (("", "sRGB"), ("_n", "Non-Color")):
        image = bpy.data.images.load(str(ROOT / f"assets/world/textures/{stem}{suffix}.png"), check_existing=True)
        image.colorspace_settings.name = color
        image.pack()
        node = nodes.new("ShaderNodeTexImage")
        node.image = image
        node.extension = "REPEAT"
        if suffix:
            normal = nodes.new("ShaderNodeNormalMap")
            normal.inputs["Strength"].default_value = 0.65
            links.new(node.outputs["Color"], normal.inputs["Color"])
            links.new(normal.outputs["Normal"], shader.inputs["Normal"])
        else:
            links.new(node.outputs["Color"], shader.inputs["Base Color"])
    return mat


class Arena:
    def __init__(self, name, seed):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.context.scene.unit_settings.system = "METRIC"
        bpy.context.scene.unit_settings.scale_length = 1.0
        self.name, self.seed = name, seed
        self.rng = random.Random(seed)
        self.floor_mat = material("ArenaTerrain", "terrain_dirt")
        self.rock_mat = material("ArenaGranite", "granite")
        self.markers = {}
        self.dressing = []
        self.boundary = []
        self.nav = []
        self.floor = None
        self.uv_errors = {"floor": 0.0, "rock": 0.0}
        self.slope = 0.0
        self.mesh_records = []
        self.rock_feet = {}

    def mesh(self, name, surface, floor=False, closed=False):
        if not surface.faces:
            raise ValueError(f"Empty mesh: {name}")
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(surface.vertices, [], surface.faces)
        mesh.update()
        if closed:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            if any(not e.is_manifold for e in bm.edges):
                raise ValueError(f"Non-manifold solid: {name}")
            bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
            # A consistent shell can still be inside out around a hole. Godot
            # uses its front faces for both rendering and one-sided collision.
            if bm.calc_volume(signed=True) < 0:
                bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
            bm.to_mesh(mesh)
            bm.free()
            mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        mesh.materials.append(self.floor_mat if floor else self.rock_mat)
        uv = mesh.uv_layers.new(name="MetricUV")
        # Each coplanar chart uses one metric orthonormal frame and world-space origin.
        # Floors remain continuous over planar platforms and ramps. Rock triangles use
        # exact metric flattening; angular creases are intentional chart seams.
        frames = {}
        max_error = 0.0
        for poly in mesh.polygons:
            normal = poly.normal.normalized()
            if floor:
                if normal.z <= 0:
                    raise ValueError(f"Downward floor face: {name}")
                self.slope = max(self.slope, math.degrees(math.acos(min(1.0, normal.z))))
            key = tuple(round(v, 5) for v in normal)
            if key not in frames:
                tangent = Vector((1, 0, 0))
                if abs(normal.x) > 0.95:
                    tangent = Vector((0, 1, 0))
                tangent = (tangent - normal * tangent.dot(normal)).normalized()
                frames[key] = (tangent, normal.cross(tangent).normalized())
            u, v = frames[key]
            for li in poly.loop_indices:
                p = mesh.vertices[mesh.loops[li].vertex_index].co
                uv.data[li].uv = (p.dot(u) * DENSITY, p.dot(v) * DENSITY)
            loops = list(poly.loop_indices)
            for ia, ib in zip(loops, loops[1:] + loops[:1]):
                pa = mesh.vertices[mesh.loops[ia].vertex_index].co
                pb = mesh.vertices[mesh.loops[ib].vertex_index].co
                edge = (pa - pb).length
                uv_edge = (uv.data[ia].uv - uv.data[ib].uv).length
                max_error = max(max_error, abs(uv_edge / (edge * DENSITY) - 1.0))
        kind = "floor" if floor else "rock"
        self.uv_errors[kind] = max(self.uv_errors[kind], max_error)
        if max_error > 0.0002:
            raise ValueError(f"UV metric error {name}: {max_error}")
        self.mesh_records.append({"name": name, "vertices": len(mesh.vertices),
                                  "triangles": len(mesh.polygons), "closed_solid": closed})
        if floor:
            if self.floor is not None:
                raise ValueError("Use one welded connected floor surface per arena")
            self.floor = surface
        return obj

    def wall(self, loop, name="BoundaryRim", width=1.3, *, radial_inset=False):
        """Closed rocky annular solid, floor interior on the left of each edge."""
        surface = Surface()
        n = len(loop)
        rings = [[] for _ in range(9)]
        if radial_inset:
            center = sum((Vector(p) for p in loop), Vector()) / n
        for i, raw in enumerate(loop):
            p = Vector(raw)
            if radial_inset:
                # At short bridge corners a full miter folds the back of the
                # cliff through its neighbour. Keep each section on its spoke.
                outward = (center - p).normalized()
                miter = 1.0
            else:
                prev, nxt = Vector(loop[(i - 1) % n]), Vector(loop[(i + 1) % n])
                edge0, edge1 = (p - prev).normalized(), (nxt - p).normalized()
                out0, out1 = Vector((edge0.y, -edge0.x, 0)), Vector((edge1.y, -edge1.x, 0))
                outward = (out0 + out1).normalized()
                miter = min(1.45, 1.0 / max(0.65, outward.dot(out1)))
            crest = 6.2 + 0.9 * math.sin(i * 0.19) + 0.45 * math.sin(i * 1.17) + self.rng.uniform(0.0, 0.8)
            shoulder = width * (1.0 + 0.18 * math.sin(i * 0.43))
            # Preserve the floor contact, then build broken ledges and a thick
            # outward talus rather than a thin, uniformly high perimeter fence.
            ledge = 0.5 + 0.5 * math.sin(i * 0.71)
            inward = max(0.0, width - 0.8) * 2.0
            points = [(0, -0.35), (-(0.16 + 0.12 * ledge) * inward, 1.5),
                      (-(0.65 + 0.55 * ledge) * inward, 3.0),
                      (-(0.25 + 0.45 * ledge) * inward, crest * 0.76), (0.25, crest),
                      (shoulder, crest + self.rng.uniform(-0.15, 0.45)),
                      (shoulder * 1.45, crest * 0.61), (width * 2.0, 1.7), (width * 2.2, -3.0)]
            for ring, (offset, z) in zip(rings, points):
                q = p + outward * offset * miter
                ring.append((q.x, q.y, p.z + z))
            if i % 4 == 0:
                self.boundary.append(tuple(p))
                self.dressing.append(rings[5][-1])
        for a, b in zip(rings, rings[1:] + rings[:1]):
            for i in range(n):
                j = (i + 1) % n
                surface.quad(a[i], a[j], b[j], b[i])
        self.mesh(name, surface, closed=True)

    def rock(self, name, center, radius, height, sides=14, *, footing=False):
        """Authored fractured strata with offset crowns, not a scaled stock primitive."""
        surface = Surface()
        cx, cy, z = center
        rings = []
        factors = [(0, 1.0), (0.21, 1.02), (0.64, 0.60), (0.91, 0.15), (1, 0.04)]
        radii = [self.rng.uniform(0.89, 1.10) for _ in range(sides)]
        for level, scale in factors:
            ring = []
            for i in range(sides):
                a = i * math.tau / sides
                r = radius * radii[i] * scale
                ring.append((cx + math.cos(a) * r + level * radius * 0.12,
                             cy + math.sin(a) * r - level * radius * 0.09,
                             z + level * height + (self.rng.uniform(-0.025, 0.025) * height if level > 0.8 else 0)))
            rings.append(ring)
        if footing:
            # A continuous rounded foot up to the first shoulder. Keep the
            # fractured faces above it and the random stream for later rocks.
            rise = height * factors[1][0]
            for j, level in enumerate((z, z + rise)):
                rings[j] = [(cx + math.cos(i * math.tau / sides) * radius,
                             cy + math.sin(i * math.tau / sides) * radius, level)
                            for i in range(sides)]
            self.rock_feet[name] = {"center": godot((cx, cy, z + rise / 2)),
                                    "radius": radius, "height": rise}
        for a, b in zip(rings, rings[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                surface.quad(a[i], a[j], b[j], b[i])
        for i in range(1, sides - 1):
            surface.triangle(rings[0][0], rings[0][i + 1], rings[0][i])
            surface.triangle(rings[-1][0], rings[-1][i], rings[-1][i + 1])
        self.mesh(name, surface, closed=True)

    def marker(self, name, position):
        obj = bpy.data.objects.new(name, None)
        obj.empty_display_type = "PLAIN_AXES"
        obj.location = position
        bpy.context.collection.objects.link(obj)
        self.markers[name] = godot(position)

    def placement_evidence(self):
        from mathutils.bvhtree import BVHTree
        floor_tree = BVHTree.FromPolygons(self.floor.vertices, self.floor.faces, all_triangles=True)
        obstacles = []
        for obj in bpy.context.scene.objects:
            if obj.type == "MESH" and obj.name.startswith(("Boundary", "Cover", "Tunnel")):
                obstacles.append(BVHTree.FromPolygons([v.co for v in obj.data.vertices],
                                                     [list(p.vertices) for p in obj.data.polygons],
                                                     all_triangles=True))
        checked = 0
        def ground(point, flat=False):
            nonlocal checked
            p = Vector(point)
            location, normal, _, _ = floor_tree.ray_cast(p + Vector((0, 0, 50)), Vector((0, 0, -1)), 100)
            if location is None or abs(location.z - p.z) > 0.001:
                raise ValueError(f"Placement misses authored floor: {point}")
            if flat and normal.z < 0.9999:
                raise ValueError(f"Placement is not flat: {point}")
            checked += 1
        def clear(point, radius):
            probe = Vector(point) + Vector((0, 0, 1.0))
            if any(tree.find_nearest(probe, radius)[0] is not None for tree in obstacles):
                raise ValueError(f"Placement intersects obstacle clearance: {point}, radius={radius}")
        positions = {name: (p[0], -p[2], p[1]) for name, p in self.markers.items()}
        for point in positions.values():
            ground(point, flat=True)
            clear(point, 1.3)
        for point in self.nav:
            ground(point)
            clear(point, 1.25)
        reward = positions["Reward"]
        clear(reward, 8.0)
        for radius in (4, 8):
            for i in range(32):
                angle = math.tau * i / 32
                ground((reward[0] + radius * math.cos(angle), reward[1] + radius * math.sin(angle), reward[2]), flat=True)
        entry = positions["Entry"]
        for x in range(-7, 8):
            point = (entry[0] + x, entry[1], entry[2])
            ground(point, flat=True)
            clear(point, 1.0)
        gates = [positions[f"Gate{i}"] for i in range(3)]
        for i, gate in enumerate(gates):
            clear(gate, 3.0)
            for other in gates[i + 1:]:
                if math.dist(gate, other) < 5.0:
                    raise ValueError("Gate separation below five meters")
            for dx in (-1.5, 0, 1.5):
                for dy in (-0.5, 0.5):
                    ground((gate[0] + dx, gate[1] + dy, gate[2]), flat=True)
        return {"floor_probe_count": checked, "reward_clear_radius_m": 8,
                "entry_clear_line_m": 14, "gate_obstacle_clearance_m": 3,
                "navigation_points_checked": len(self.nav)}

    def roof(self, radius, crown=22, edge=14, y_scale=1.0):
        """Closed fractured vault slab, separate so forest can hide Roof* entirely."""
        surface = Surface()
        underside = []
        for fraction in (0.2, 0.55, 0.8, 1.0):
            loop = []
            for i, (x, y) in enumerate(octagon(radius * fraction, y_scale=y_scale, subdivisions=8)):
                height = edge + (crown - edge) * (1.0 - fraction * fraction)
                height += 0.32 * math.sin(i * 1.31 + fraction * 4)
                loop.append((x, y, height))
            underside.append(loop)
        top = [[(x, y, z + 1.2) for x, y, z in loop] for loop in underside]
        count = len(underside[0])
        for i in range(count):
            j = (i + 1) % count
            surface.triangle((0, 0, crown), underside[0][j], underside[0][i])
            surface.triangle((0, 0, crown + 1.2), top[0][i], top[0][j])
            surface.quad(underside[-1][i], underside[-1][j], top[-1][j], top[-1][i])
        for rings, reverse in ((underside, True), (top, False)):
            for inner, outer in zip(rings, rings[1:]):
                for i in range(count):
                    j = (i + 1) % count
                    points = [inner[i], outer[i], outer[j], inner[j]]
                    surface.quad(*(reversed(points) if reverse else points))
        self.mesh("RoofFracturedVault", surface, closed=True)
        enclosure = Surface()
        wall_rings = [[] for _ in range(6)]
        for i, (x, y, height) in enumerate(underside[-1]):
            for ring, (offset, z) in zip(wall_rings, ((0, -4), (0.12, edge * 0.4),
                                                     (0.22, edge * 0.75), (0, height + 1.2),
                                                     (1.0, height + 1.2), (1.0, -4))):
                factor = (radius + offset) / radius
                ring.append((x * factor, y * factor, z))
        for a, b in zip(wall_rings, wall_rings[1:] + wall_rings[:1]):
            for i in range(count):
                j = (i + 1) % count
                enclosure.quad(a[i], a[j], b[j], b[i])
        self.mesh("RoofEnclosure", enclosure, closed=True)

    def finish(self, layout, sources=None, cave_variant=True):
        required = {"Entry", "Reward", "Gate0", "Gate1", "Gate2", "Safe"}
        if set(self.markers) != required:
            raise ValueError("Missing marker contract")
        if self.slope >= 32:
            raise ValueError(f"Floor exceeds traversal slope: {self.slope}")
        count = components(self.floor)
        if count != 1:
            raise ValueError(f"Disconnected floor: {count}")
        placement = self.placement_evidence()
        for obj in bpy.context.scene.objects:
            if obj.type != "MESH" or not obj.name.startswith("Floor"):
                continue
            colors = obj.data.color_attributes.new(name="TerrainWear", type="FLOAT_COLOR", domain="POINT")
            obj.data.color_attributes.active_color = colors
            for vertex, color in zip(obj.data.vertices, colors.data):
                p = vertex.co
                wear = 0.35 + 0.18 * math.sin(p.x * 0.15) * math.cos(p.y * 0.13)
                for marker in self.markers.values():
                    distance = math.hypot(p.x - marker[0], p.y + marker[2])
                    wear = max(wear, 0.8 * max(0.0, 1.0 - distance / 7.0))
                color.color = (1.0, 1.0, 1.0, wear)
        DEST.mkdir(parents=True, exist_ok=True)
        path = DEST / f"{self.name}.glb"
        bpy.ops.object.select_all(action="SELECT")
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True,
                                  export_materials="EXPORT", export_texcoords=True,
                                  export_normals=True, export_tangents=True,
                                  export_vertex_color="ACTIVE",
                                  export_animations=False, export_skins=False, use_selection=True)
        evidence = validate_glb(path, self.markers)
        source_paths = sources or [Path(__file__), ROOT / f"tools/arena_{self.name}.py",
                                   ROOT / "tools/arena_caves.py"]
        texture_paths = [ROOT / f"assets/world/textures/{stem}{suffix}.png"
                         for stem in ("terrain_dirt", "granite") for suffix in ("", "_n")]
        metadata = {
            "schema": 1, "id": self.name,
            "blender": {"version": bpy.app.version_string, "seed": self.seed},
            "units": "meters", "up_axis": "Y",
            "glb": {"file": path.name, "sha256": sha(path)},
            "markers": self.markers,
            "boundary_points": [godot(p) for p in self.boundary],
            "dressing_points": [godot(p) for p in self.dressing],
            "navigation_test_points": [godot(p) for p in self.nav],
            "geometry": {**evidence, "source_meshes": self.mesh_records,
                         "floor_max_slope_degrees": self.slope,
                         "floor_connected_components": count,
                         "placement_evidence": placement,
                         "floor_surface": "Intentional connected open walkable surface; static trimesh collision required"},
            "uv": {"repeats_per_meter": DENSITY,
                   "rock_max_relative_edge_error": self.uv_errors["rock"],
                   "floor_max_relative_edge_error": self.uv_errors["floor"],
                   "zero_area_triangles": 0,
                   "floor_charts": "Continuous metric planar charts, seams only at slope creases",
                   "rock_charts": "Orthonormal per-face metric flattening"},
            "source": {"scripts": [{"file": str(p.relative_to(ROOT)).replace("\\", "/"), "sha256": sha(p)} for p in source_paths],
                       "textures": [{"file": str(p.relative_to(ROOT)).replace("\\", "/"), "sha256": sha(p)} for p in texture_paths],
                       "license": "CC BY-NC-SA 4.0",
                       "provenance": "Original geometry authored for Blood Champions through the included deterministic Blender scripts. Existing repository procedural terrain_dirt and granite textures reused unchanged; no external models or texture downloads."},
            "layout": layout,
        }
        if self.rock_feet:
            metadata["rock_feet"] = self.rock_feet
        (DEST / f"{self.name}.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
        print("ARENA_RESULT " + json.dumps({"id": self.name, "geometry": evidence,
                                           "uv": metadata["uv"], "slope": self.slope,
                                           "sha256": metadata["glb"]["sha256"]}))
        if cave_variant:
            from arena_caves import build_variant
            build_variant(self, layout)


def validate_glb(path, markers):
    """Decode the actual exported buffer/accessors, including triangle and UV evidence."""
    data = path.read_bytes()
    magic, version, length = struct.unpack_from("<4sII", data)
    if magic != b"glTF" or version != 2 or length != len(data):
        raise ValueError("Invalid GLB header")
    offset, document, binary = 12, None, None
    while offset < len(data):
        size, kind = struct.unpack_from("<II", data, offset)
        chunk = data[offset + 8:offset + 8 + size]
        if kind == 0x4E4F534A:
            document = json.loads(chunk)
        elif kind == 0x004E4942:
            binary = chunk
        offset += size + 8
    if document["asset"]["version"] != "2.0" or binary is None:
        raise ValueError("Missing GLB document/buffer")
    formats = {5120: "b", 5121: "B", 5122: "h", 5123: "H", 5125: "I", 5126: "f"}
    widths = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
    decoded = {}
    def accessor(index):
        if index in decoded:
            return decoded[index]
        a = document["accessors"][index]
        view = document["bufferViews"][a["bufferView"]]
        fmt = "<" + formats[a["componentType"]] * widths[a["type"]]
        size = struct.calcsize(fmt)
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        stride = view.get("byteStride", size)
        if start + stride * (a["count"] - 1) + size > view.get("byteOffset", 0) + view["byteLength"]:
            raise ValueError("Accessor exceeds buffer view")
        rows = [struct.unpack_from(fmt, binary, start + i * stride) for i in range(a["count"])]
        if not all(math.isfinite(v) for row in rows for v in row):
            raise ValueError("Nonfinite accessor data")
        decoded[index] = rows
        return rows
    for index in range(len(document["accessors"])):
        accessor(index)
    bounds = [[math.inf] * 3, [-math.inf] * 3]
    vertices = triangles = 0
    max_uv_error = 0.0
    for node in document["nodes"]:
        if "mesh" not in node:
            continue
        if any(k in node for k in ("matrix", "translation", "rotation", "scale")):
            raise ValueError("Arena meshes must have identity exported transforms")
        mesh = document["meshes"][node["mesh"]]
        for primitive in mesh["primitives"]:
            if primitive.get("mode", 4) != 4:
                raise ValueError("Expected triangle GLB primitive")
            attrs = primitive["attributes"]
            ps, uvs, normals = accessor(attrs["POSITION"]), accessor(attrs["TEXCOORD_0"]), accessor(attrs["NORMAL"])
            if not (len(ps) == len(uvs) == len(normals)):
                raise ValueError("Mismatched vertex accessors")
            if node["name"].startswith("Floor"):
                if any(n[1] <= 0 for n in normals):
                    raise ValueError("Exported floor normals must face Godot +Y")
                colors = accessor(attrs["COLOR_0"])
                if len(colors) != len(ps) or any(len(c) != 4 for c in colors):
                    raise ValueError("Missing terrain tint/wear colors")
            indices = [row[0] for row in accessor(primitive["indices"])]
            if len(indices) % 3 or max(indices) >= len(ps):
                raise ValueError("Invalid index buffer")
            vertices += len(ps)
            triangles += len(indices) // 3
            for p in ps:
                for d in range(3):
                    bounds[0][d] = min(bounds[0][d], p[d])
                    bounds[1][d] = max(bounds[1][d], p[d])
            for i in range(0, len(indices), 3):
                ids = indices[i:i + 3]
                p = [Vector(ps[j]) for j in ids]
                uv = [Vector(uvs[j]) for j in ids]
                if (p[1] - p[0]).cross(p[2] - p[0]).length < 1e-8:
                    raise ValueError("Zero-area exported triangle")
                area_uv = (uv[1].x - uv[0].x) * (uv[2].y - uv[0].y) - (uv[1].y - uv[0].y) * (uv[2].x - uv[0].x)
                if abs(area_uv) < 1e-10:
                    raise ValueError("Zero-area exported UV triangle")
                for j in range(3):
                    ratio = (uv[j] - uv[(j + 1) % 3]).length / ((p[j] - p[(j + 1) % 3]).length * DENSITY)
                    max_uv_error = max(max_uv_error, abs(ratio - 1))
            material_data = document["materials"][primitive["material"]]
            material_data["pbrMetallicRoughness"]["baseColorTexture"]["index"]
            material_data["normalTexture"]["index"]
    if max_uv_error > 0.0003:
        raise ValueError(f"Exported UV metric error: {max_uv_error}")
    if len(document.get("images", [])) != 4:
        raise ValueError("Expected four embedded repository textures")
    for image in document["images"]:
        if "uri" in image or "bufferView" not in image:
            raise ValueError("Textures must be embedded")
    nodes = {n["name"]: n for n in document["nodes"]}
    for name, point in markers.items():
        actual = nodes[name].get("translation", [0, 0, 0])
        if any(abs(a - b) > 1e-5 for a, b in zip(actual, point)):
            raise ValueError(f"Marker coordinate conversion failed: {name}")
    return {"meshes": len(document["meshes"]), "vertices": vertices, "triangles": triangles,
            "materials": len(document["materials"]), "embedded_images": len(document["images"]),
            "bounds": {"min": bounds[0], "max": bounds[1]},
            "exported_uv_max_relative_edge_error": max_uv_error,
            "accessors_validated": len(document["accessors"])}
