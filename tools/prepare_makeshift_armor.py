"""Author the Makeshift armor set on the Ranger's own skeleton.

Run python tools/build_makeshift_armor.py. Only the Ranger supplies the rig,
head, idle action and arm landmarks. The checked-in bare body is the glove
last and the reference for exposed feet. All new cuts are in bind metres,
+X left, -Y forward, +Z up; the old equipment is neither worn nor copied.
"""

from __future__ import annotations

import json
import math
import os
import struct
import sys
from pathlib import Path

import numpy as np
import bmesh
import bpy
from mathutils import Matrix, Vector

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_styles as styles  # noqa: E402
import makeshift_patterns as patterns  # noqa: E402
import makeshift_surface as paint  # noqa: E402
import prepare_forest_mobs as mobs  # noqa: E402

ROOT = styles.ROOT
FPS = styles.FPS

RANGER = ROOT / "assets" / "characters" / "ironwood_ranger.glb"
OUTPUT = ROOT / "assets" / "characters" / "armor" / "ironwood_makeshift.glb"
WORKSPACE = ROOT / ".runtime" / "makeshift-armor"
CAPTURES = WORKSPACE / "captures"
TEXTURES = WORKSPACE / "textures"

SLOTS = ("head", "chest", "hands", "legs", "feet")
NODE_NAME = {slot: f"Armor_Makeshift_{slot.capitalize()}" for slot in SLOTS}

NAKED = OUTPUT.with_name('ironwood_naked.glb')
MATERIAL_NAME = {role: f'Makeshift_{role.capitalize()}' for role in paint.CARDS}
TRIANGLE_BUDGET = 22_000
RIG: bpy.types.Object | None = None
IDLE_ACTION: bpy.types.Action | None = None


def cut_gloves(kit):
    """Drape close gloves on the same articulated hands used by the grip solve.

    Keep the distal skin topology and four-way weights, weld the source UV cuts
    before padding along the normals and hide the opening deep in the bracer.
    """
    source = bpy.data.objects['Armor_Naked_Hands']
    mesh = source.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if abs(v.co.x) < .618], context='VERTS')
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.00001)
    bm.normal_update()
    layer = bm.verts.layers.deform.active
    uv = bm.loops.layers.uv.active
    indices = {}
    for v in bm.verts:
        weights = {source.vertex_groups[i].name: w for i,w in v[layer].items() if w > 1e-6}
        total = sum(weights.values())
        indices[v] = len(kit.verts)
        kit.verts.append(v.co + v.normal * .0024)
        kit.weights.append({key: value / total for key,value in weights.items()})
    for face in bm.faces:
        kit.face('glove', [indices[v] for v in face.verts], [loop[uv].uv for loop in face.loops])
    bm.free()


def head_clearance(obj):
    # Archer's chamber guide measures in Head space about this offset.
    frame = RIG.data.bones['Head'].matrix_local.inverted()
    origin = Vector((0,.09,.01))
    points = [frame @ v.co - origin for v in obj.data.vertices]
    limits = (.196, .142, .287, .334)
    actual = (max(math.hypot(p.x,p.z) for p in points), -min(p.y for p in points),
              max(p.y for p in points), max(p.length for p in points))
    print('MS_HEAD_SHELL', actual)
    if any(a > b for a,b in zip(actual, limits)):
        raise SystemExit(f'Head outside chamber guide: {actual} vs {limits}')
    return dict(zip(('radial','below','above','sphere'), [round(a,5) for a in actual]))


def join_slot(parts: list[bpy.types.Object], name: str) -> bpy.types.Object:
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    target = parts[0]
    target.select_set(True)
    for obj in parts[1:]:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = target
    if len(parts) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    joined.data.name = name
    bpy.ops.object.shade_smooth()
    return joined


# ---------------------------------------------------------------------------
# Weight validation (fails the build, not just a log line)


def validate_piece(piece: bpy.types.Object, claimed: list[str]) -> list[str]:
    problems: list[str] = []
    bones = {bone.name for bone in RIG.data.bones}
    for bone in claimed:
        if bone not in bones:
            problems.append(f"{piece.name}: bone {bone!r} is not in the ranger skeleton")
    groups = {group.index: group.name for group in piece.vertex_groups}
    used: dict[str, int] = {name: 0 for name in groups.values()}
    unweighted = 0
    for vertex in piece.data.vertices:
        total = 0.0
        for entry in vertex.groups:
            name = groups.get(entry.group)
            if name is None:
                continue
            if name not in bones:
                problems.append(f"{piece.name}: vertex group {name!r} is not a ranger bone")
            total += entry.weight
            used[name] += 1
        if len(vertex.groups) > 4:
            problems.append(f'{piece.name}: vertex {vertex.index} exceeds four skin weights')
        if total <= 1e-5:
            unweighted += 1
        elif abs(total - 1.0) > 1e-3:
            problems.append(f"{piece.name}: weights on vertex {vertex.index} sum to {total:.4f}")
    if unweighted:
        problems.append(f"{piece.name}: {unweighted} vertices carry no weight")
    for bone in claimed:
        if bone in bones and used.get(bone, 0) == 0:
            problems.append(f"{piece.name}: claimed bone {bone!r} has an empty vertex group")
    for name, count in used.items():
        if count == 0:
            problems.append(f"{piece.name}: vertex group {name!r} is empty")
    return problems


# ---------------------------------------------------------------------------
# Clearance: measured against the posed Ranger, not assumed


def clearance_report(objects: list[bpy.types.Object], refs: list[str], label: str,
                     strict: list[str]) -> tuple[list[str], dict]:
    """Gate co-visible landmarks; also record crossings in hidden volumes."""
    from mathutils.bvhtree import BVHTree

    problems: list[str] = []
    report: dict[str, dict] = {}
    depsgraph = bpy.context.evaluated_depsgraph_get()
    trees: dict[str, BVHTree] = {}
    for name in refs:
        trees[name] = BVHTree.FromObject(bpy.data.objects[name], depsgraph)
    for piece in objects:
        own = BVHTree.FromObject(piece, depsgraph)
        evaluated = piece.evaluated_get(depsgraph)
        mesh = evaluated.to_mesh()
        points = [vertex.co for vertex in mesh.vertices]
        entry: dict[str, dict] = {}
        for ref, tree in trees.items():
            hits = own.overlap(tree)
            # Only triangles that already cross get a depth estimate: near the
            # surface the nearest face normal is a reliable inside test.
            depth = 0.0
            for pair in hits:
                centre = mesh.polygons[pair[0]].center
                location, normal, _index, _distance = tree.find_nearest(centre)
                if location is None:
                    continue
                depth = max(depth, -(centre - location).dot(normal))
            closest = 1e9
            for point in points:
                location, _normal, _index, distance = tree.find_nearest(point)
                if location is not None:
                    closest = min(closest, distance)
            entry[ref] = {
                "intersections": len(hits),
                "max_depth_mm": round(depth * 1000.0, 2),
                "nearest_mm": round(closest * 1000.0, 2),
            }
            print(f"MS_CLEARANCE {label} {piece.name} vs {ref} intersections={len(hits)} "
                  f"depth={depth * 1000.0:.2f}mm nearest={closest * 1000.0:.1f}mm")
            if hits and os.environ.get("MS_DEBUG_OVERLAP"):
                indices = sorted({pair[0] for pair in hits})
                sample = [piece.data.polygons[index].center
                          for index in indices[::max(1, len(indices) // 5)]][:5]
                print(f"MS_HITS {label} {piece.name} vs {ref} "
                      + " ".join(f"({c.x:.3f},{c.y:.3f},{c.z:.3f})" for c in sample))
            if hits and ref in strict:
                problems.append(f"{label}: {len(hits)} triangles of {piece.name} cross {ref}")

        report[piece.name] = entry
        evaluated.to_mesh_clear()
    return problems, report


# ---------------------------------------------------------------------------
# UV atlas + PBR bake


# Used with join_slot by the naked garment generator. Makeshift cuts instead
# have explicit grain-aligned UVs authored on their patterns before bending.
def unwrap_piece(piece: bpy.types.Object, cells: dict[int, tuple[float, float, float, float]]) -> None:
    mobs.set_active(piece)
    if not piece.data.uv_layers:
        piece.data.uv_layers.new(name="UVMap")
    piece.data.uv_layers[0].name = "UVMap"
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.context.tool_settings.mesh_select_mode = (False, False, True)
    bpy.ops.mesh.select_mode(type="FACE")
    bpy.ops.object.mode_set(mode="OBJECT")
    index_in_pieces = cells
    for slot, rect in index_in_pieces.items():
        bpy.ops.object.mode_set(mode="EDIT")
        bm = bmesh.from_edit_mesh(piece.data)
        for face in bm.faces:
            face.select = face.material_index == slot
        bmesh.update_edit_mesh(piece.data)
        bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.010)
        bpy.ops.uv.pack_islands(margin=0.004)
        bpy.ops.object.mode_set(mode="OBJECT")
        uv = piece.data.uv_layers[0].data
        loops = [li for polygon in piece.data.polygons if polygon.material_index == slot
                 for li in polygon.loop_indices]
        if not loops:
            continue
        us = [uv[li].uv[0] for li in loops]
        vs = [uv[li].uv[1] for li in loops]
        u0, u1 = min(us), max(us)
        v0, v1 = min(vs), max(vs)
        su = 1.0 / max(1e-6, u1 - u0)
        sv = 1.0 / max(1e-6, v1 - v0)
        for li in loops:
            u, v = uv[li].uv
            uv[li].uv = (rect[0] + (u - u0) * su * (rect[1] - rect[0]),
                         rect[2] + (v - v0) * sv * (rect[3] - rect[2]))
    piece.data.update()


def bake_surface(surface: str) -> None:
    size = paint.SIZE[surface]
    albedo, normals, roughness = paint.atlas(surface)
    prefix = MATERIAL_NAME[surface]
    images = {
        "albedo": mobs.new_image(prefix + "_albedo", size, albedo, False, TEXTURES),
        "normal": mobs.new_image(prefix + "_normal", size, np.clip(normals, 0.0, 1.0), True, TEXTURES),
        "roughness": mobs.new_image(prefix + "_roughness", size, roughness, True, TEXTURES),
    }
    material = bpy.data.materials.get(prefix)
    if material is None:
        material = bpy.data.materials.new(prefix)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    for node in list(nodes):
        if node.type != "OUTPUT_MATERIAL":
            nodes.remove(node)
    output = nodes.get("Material Output") or nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (-260, 0)
    bsdf.inputs["Base Color"].default_value = (0.6, 0.6, 0.6, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.8
    bsdf.inputs["Specular IOR Level"].default_value = 0.30
    links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])
    colour = nodes.new("ShaderNodeTexImage")
    colour.image = images["albedo"]
    colour.location = (-900, 220)
    links.new(colour.outputs["Color"], bsdf.inputs["Base Color"])
    normal_tex = nodes.new("ShaderNodeTexImage")
    normal_tex.image = images["normal"]
    normal_tex.location = (-900, -220)
    normal_tex.image.colorspace_settings.name = "Non-Color"
    normal_node = nodes.new("ShaderNodeNormalMap")
    normal_node.location = (-620, -220)
    normal_node.inputs["Strength"].default_value = 1.0
    links.new(normal_tex.outputs["Color"], normal_node.inputs["Color"])
    links.new(normal_node.outputs["Normal"], bsdf.inputs["Normal"])
    rough_tex = nodes.new("ShaderNodeTexImage")
    rough_tex.image = images["roughness"]
    rough_tex.location = (-900, -520)
    rough_tex.image.colorspace_settings.name = "Non-Color"
    links.new(rough_tex.outputs["Color"], bsdf.inputs["Roughness"])
    nodes.active = colour
    print('MS_BAKE', surface, size, paint.CARDS[surface], flush=True)


# ---------------------------------------------------------------------------
# Export + measured metadata


def measure_arm_limit(action: bpy.types.Action) -> list[tuple[float, float]]:
    """Where the ranger's own arms sit for the whole idle cycle, by height."""
    if RIG.animation_data is None:
        RIG.animation_data_create()
    RIG.animation_data.action = action
    if getattr(action, "slots", None):
        RIG.animation_data.action_slot = action.slots[0]
    samples: dict[int, float] = {}
    scene = bpy.context.scene
    for frame in range(0, max(1, int(2.0 * FPS)), max(1, FPS // 6)):
        scene.frame_set(frame)
        depsgraph = bpy.context.evaluated_depsgraph_get()
        for name in ("Male_Ranger_Arms", "Male_Ranger_Arms_Bracer"):
            obj = bpy.data.objects.get(name)
            if obj is None:
                continue
            mesh = obj.evaluated_get(depsgraph).to_mesh()
            for vertex in mesh.vertices:
                point = obj.matrix_world @ vertex.co
                if abs(point.x) < 0.08:
                    continue
                band = int(round(point.z / 0.02))
                value = abs(point.x)
                if band not in samples or value < samples[band]:
                    samples[band] = value
            obj.evaluated_get(depsgraph).to_mesh_clear()
    scene.frame_set(0)
    RIG.animation_data.action = None
    reset_pose()
    stations = [(round(band*.02, 2), round(value,4)) for band,value in sorted(samples.items())]
    print('MS_ARM_LIMIT', stations[::3])
    return stations


def measure_joins():
    """Opposite of clearance: the two sides of each seam must overlap."""
    from mathutils.bvhtree import BVHTree
    graph = bpy.context.evaluated_depsgraph_get()
    trees = {k: BVHTree.FromObject(bpy.data.objects[name], graph) for k,name in NODE_NAME.items()}
    report = {}
    for a,b in (('hands','chest'),('feet','legs'),('legs','chest')):
        mesh = bpy.data.objects[NODE_NAME[a]].data
        contacts = trees[a].overlap(trees[b])
        counts = [sum(mesh.polygons[i].center.x * sign > 0 for i,_ in contacts) for sign in (1,-1)]
        if min(counts) == 0:
            raise SystemExit(f'Open {a}/{b} interface: {counts}')
        report[f'{a}_{b}'] = counts
    print('MS_JOINS_LR', report)
    return report


def reset_pose() -> None:
    if RIG.animation_data:
        RIG.animation_data.action = None
    for pose_bone in RIG.pose.bones:
        pose_bone.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()


def export(pieces: list[bpy.types.Object]) -> None:
    reset_pose()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    RIG.select_set(True)
    for piece in pieces:
        piece.select_set(True)
    bpy.context.view_layer.objects.active = RIG
    bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT),
        export_format="GLB",
        use_selection=True,
        export_animations=False,
        export_force_sampling=True,
        export_frame_range=False,
        export_yup=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
        export_skins=True,
    )


def read_bind(path: Path):
    """Read the exported joint contract, independent of Blender's in-memory rig."""
    with path.open('rb') as stream:
        stream.seek(12)
        length, _ = struct.unpack('<II', stream.read(8))
        doc = json.loads(stream.read(length))
        skin = doc['skins'][0]
        joints = [doc['nodes'][i]['name'] for i in skin['joints']]
        accessor = doc['accessors'][skin['inverseBindMatrices']]
        view = doc['bufferViews'][accessor['bufferView']]
        stream.seek(8 + view.get('byteOffset',0) + accessor.get('byteOffset',0), 1)
        matrices = np.frombuffer(stream.read(64*len(joints)), dtype='<f4')
    return doc, joints, matrices


def write_metadata(pieces: list[bpy.types.Object], clearance: dict) -> dict:
    document, bones, bind = read_bind(OUTPUT)
    _, source_bones, source_bind = read_bind(RANGER)
    if bones != source_bones:
        raise SystemExit('Makeshift joint order differs from Ranger')
    delta = float(np.abs(bind-source_bind).max())
    if delta > 1e-5:
        raise SystemExit(f'Ranger inverse bind changed: {delta}')
    print('MS_BIND_MAX_DELTA', delta)
    nodes = document['nodes']
    node_index = {node.get("name", ""): index for index, node in enumerate(nodes)}
    pieces_meta: dict[str, dict] = {}
    total = 0
    for piece in pieces:
        index = node_index.get(piece.name)
        if index is None:
            raise SystemExit(f"exported GLB is missing node {piece.name}")
        mesh = document["meshes"][nodes[index]["mesh"]]
        position_accessors = [primitive["attributes"]["POSITION"] for primitive in mesh["primitives"]]
        bounds_min = [min(document["accessors"][a]["min"][axis] for a in position_accessors)
                      for axis in range(3)]
        bounds_max = [max(document["accessors"][a]["max"][axis] for a in position_accessors)
                      for axis in range(3)]
        triangles = 0
        for primitive in mesh["primitives"]:
            if "indices" in primitive:
                triangles += document["accessors"][primitive["indices"]]["count"] // 3
        used = sorted(group.name for group in piece.vertex_groups)
        pieces_meta[piece.name] = {
            "slot": piece.name.split("_")[-1].lower(),
            "bones": used,
            "triangles": triangles,
            "bounds_min": [round(value, 5) for value in bounds_min],
            "bounds_max": [round(value, 5) for value in bounds_max],
            "vertices": sum(document["accessors"][primitive["attributes"]["POSITION"]]["count"]
                            for primitive in mesh["primitives"]),
        }
        total += triangles
    metadata = {
        "asset": OUTPUT.name,
        "set": "makeshift",
        "display": "Makeshift",
        "skeleton": "Armature/Skeleton3D",
        "bone_count": len(bones),
        "bone_names": bones,
        "inverse_bind_max_delta": delta,
        "atlas_edges": {MATERIAL_NAME[k]: size for k,size in paint.SIZE.items()},
        "slots": list(SLOTS),
        "pieces": pieces_meta,
        "total_triangles": total,
        "triangle_budget": TRIANGLE_BUDGET,
        "materials": [material.get("name", "") for material in document.get("materials", [])],
        "embedded_images": len(document.get("images", [])),
        "image_mime_types": sorted({image.get("mimeType", "") for image in document.get("images", [])}),
        "animations": [animation.get("name", "") for animation in document.get("animations", [])],
        "forward": [0, 0, 1],
        "up": [0, 1, 0],
        "unit": "metres",
        "rest_height": max(p['bounds_max'][1] for p in pieces_meta.values()),
        "clearance": clearance,
        "authoring_fps": FPS,
        "source": (
            "Original patterns and PBR paint, Ranger rig and landmarks, gloves draped on "
            "the checked-in naked hand skin (Quaternius derivative; assets/characters/LICENSE.txt)"
        ),
        "reproducer": "python tools/build_makeshift_armor.py",
    }
    path = OUTPUT.with_suffix(".json")
    path.write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
    print("MS_METADATA", path)
    return metadata


# ---------------------------------------------------------------------------
# Captures


def add_area_light(name: str, location: Vector, colour, energy: float, size: float):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = energy
    data.size = size
    data.color = colour
    light = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(light)
    light.location = location
    light.rotation_euler = (Vector((0.0, 0.0, 1.10)) - location).to_track_quat("-Z", "Y").to_euler()
    return light


def stage_capture_visibility() -> None:
    """Hide everything the Makeshift kit replaces.

    The runtime swaps a whole slot at a time, so the leather outfit and the
    other three sets are not worn at once with this kit; a capture that showed
    them would photograph a wardrobe instead of the piece.
    """
    hidden = 0
    for obj in bpy.data.objects:
        if obj.type != "MESH" or obj.name.startswith("Armor_Makeshift_"):
            continue
        if not obj.name.startswith('Ranger_Head_'):
            obj.hide_render = True
            obj.hide_viewport = True
            hidden += 1
    print("MS_CAPTURE_HIDDEN", hidden)


def render_captures(metadata: dict) -> None:
    CAPTURES.mkdir(parents=True, exist_ok=True)
    stage_capture_visibility()
    scene = bpy.context.scene
    scene.render.resolution_x = 900
    scene.render.resolution_y = 1000
    scene.render.film_transparent = True
    # Near-black bark on a near-black character needs an explicit lift or the
    # captures photograph a silhouette.
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 1.00
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    world = bpy.data.worlds.new("MakeshiftPreviewWorld")
    world.use_nodes = True
    background = world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = (0.045, 0.055, 0.050, 1.0)
    background.inputs["Strength"].default_value = 1.0
    scene.world = world

    lowest = min(piece["bounds_min"][1] for piece in metadata["pieces"].values())
    highest = max(piece["bounds_max"][1] for piece in metadata["pieces"].values())
    middle = (lowest + highest) * 0.5
    span = max(1.0, highest - lowest)
    ortho = span * 1.12
    distance = span * 1.9 + 2.0
    head_z = RIG.data.bones['Head'].head_local.z + .17
    camera_specs = {
        # The Ranger faces -Y, so front and three-quarter sit on the -Y side.
        "front": ((0.0, -distance, middle + span * 0.02), (0.0, 0.0, middle), "ORTHO", ortho),
        "back": ((0.0, distance, middle + span * 0.02), (0.0, 0.0, middle), "ORTHO", ortho),
        "side": ((distance * 0.98, -distance * 0.12, middle + span * 0.02),
                 (0.0, 0.0, middle), "ORTHO", ortho),
        "threeq": ((-distance * 0.62, -distance * 0.74, middle + span * 0.12),
                   (0.0, 0.0, middle), "ORTHO", ortho * 1.05),
        "helmet": ((-span * 0.30, -span * 0.46, head_z + 0.10),
                   (0.0, 0.0, head_z), "ORTHO", span * 0.34),
        # Gameplay distance: a third-person camera about five metres out on
        # bright grass, which is the only view that proves the bone/leather
        # values separate against the world the kit is worn in.
        "gameplay": ((-2.95, -4.25, middle + 0.34), (0.0, 0.0, middle - 0.02),
                     "PERSP", 50.0),
    }
    cameras = {}
    for name, (location, target, kind, scale) in camera_specs.items():
        data = bpy.data.cameras.new(name)
        data.type = kind
        if kind == "ORTHO":
            data.ortho_scale = scale
        else:
            data.lens = scale
        camera = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(camera)
        camera.location = location
        camera.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
        cameras[name] = camera

    bpy.ops.mesh.primitive_plane_add(size=16.0, location=(0.0, 0.0, -0.018))
    ground = bpy.context.object
    ground.name = "PreviewGround"
    ground_mat = bpy.data.materials.new("PreviewGround")
    ground_mat.use_nodes = True
    ground_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.055, 0.062, 0.052, 1.0)
    ground_mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.94
    ground.data.materials.append(ground_mat)
    grass_mat = bpy.data.materials.new("PreviewGrass")
    grass_mat.use_nodes = True
    grass_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.21, 0.36, 0.09, 1.0)
    grass_mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.90
    grass_world = bpy.data.worlds.new("MakeshiftGrassWorld")
    grass_world.use_nodes = True
    grass_background = grass_world.node_tree.nodes["Background"]
    grass_background.inputs["Color"].default_value = (0.30, 0.44, 0.15, 1.0)
    grass_background.inputs["Strength"].default_value = 1.4

    scale = span / 2.4
    key = add_area_light("PreviewKey", Vector((2.8, -3.4, 3.1)) * scale,
                         (1.0, 0.93, 0.84), 520.0 * scale * scale, 2.4 * scale)
    fill = add_area_light("PreviewFill", Vector((-3.4, -2.4, 1.5)) * scale,
                          (0.58, 0.70, 0.92), 130.0 * scale * scale, 3.0 * scale)
    rim = add_area_light("PreviewRim", Vector((-1.3, -3.4, 3.0)) * scale,
                         (1.0, 0.52, 0.32), 260.0 * scale * scale, 2.0 * scale)
    for light in (key, fill, rim):
        light.data.shape = "DISK"

    def render(view: str, path: Path, engine: str) -> None:
        # The gameplay shot is framed for the world, not for an asset sheet.
        on_grass = view == "gameplay"
        if on_grass:
            scene.render.resolution_x = 1000
            scene.render.resolution_y = 640
        else:
            scene.render.resolution_x = 900
            scene.render.resolution_y = 1000
        scene.world = grass_world if on_grass else world
        ground.data.materials[0] = grass_mat if on_grass else ground_mat
        scene.render.engine = engine
        if engine == "BLENDER_WORKBENCH":
            scene.display.shading.light = "STUDIO"
            scene.display.shading.show_shadows = True
            scene.display.shading.show_cavity = True
            scene.display.shading.cavity_type = "BOTH"
            scene.display.shading.show_specular_highlight = False
            scene.display.shading.color_type = "TEXTURE"
            scene.display.shading.studiolight_intensity = 1.6
            scene.render.film_transparent = not on_grass
        else:
            scene.cycles.device = "CPU"
            scene.cycles.samples = 10
            scene.cycles.use_denoising = True
            scene.cycles.max_bounces = 4
            scene.render.film_transparent = False
            scene.view_settings.exposure = 0.10
        scene.camera = cameras[view]
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)

    # Rest (bind) pass: the neutral read of every silhouette.
    reset_pose()
    for view in ("front", "back", "side", "threeq", "helmet", "gameplay"):
        render(view, CAPTURES / f"kit_rest_{view}.png", "BLENDER_WORKBENCH")
    render("threeq", CAPTURES / "kit_rest_threeq_lit.png", "CYCLES")
    render("helmet", CAPTURES / "helmet_rest_lit.png", "CYCLES")
    render("gameplay", CAPTURES / "kit_rest_gameplay_lit.png", "CYCLES")

    # Idle pass: proves the deformation holds where the arms and knees move.
    if IDLE_ACTION is not None:
        if RIG.animation_data is None:
            RIG.animation_data_create()
        RIG.animation_data.action = IDLE_ACTION
        if getattr(IDLE_ACTION, "slots", None):
            RIG.animation_data.action_slot = IDLE_ACTION.slots[0]
        scene.frame_set(int(0.25 * FPS))
        bpy.context.view_layer.update()
        for view in ("front", "threeq"):
            render(view, CAPTURES / f"kit_idle_{view}.png", "BLENDER_WORKBENCH")
        render("threeq", CAPTURES / "kit_idle_threeq_lit.png", "CYCLES")
        scene.frame_set(0)
        RIG.animation_data.action = None
    reset_pose()
    print("MS_CAPTURES", CAPTURES)


# ---------------------------------------------------------------------------
# Main


def main() -> None:
    global RIG, IDLE_ACTION

    mobs.reset_scene()
    WORKSPACE.mkdir(parents=True, exist_ok=True)
    TEXTURES.mkdir(parents=True, exist_ok=True)
    print("MS_BEGIN", RANGER)

    bpy.ops.import_scene.gltf(filepath=str(RANGER))
    rigs = [obj for obj in bpy.data.objects if obj.type == "ARMATURE"]
    if not rigs:
        raise SystemExit("ranger GLB contains no armature")
    RIG = rigs[0]
    IDLE_ACTION = next((action for action in bpy.data.actions if action.name == "Idle_Loop"), None)
    if IDLE_ACTION is None or len(RIG.data.bones) != 65:
        raise SystemExit('Expected the 65-bone Ranger and Idle_Loop')
    bpy.ops.import_scene.gltf(filepath=str(NAKED))
    # Both templates use the same bind frame. Evaluate the bare landmarks on
    # this build's one live armature for the idle clearance measurements.
    for name in ('Armor_Naked_Feet', 'Armor_Naked_Hands'):
        obj = bpy.data.objects[name]
        obj.parent = RIG
        obj.matrix_parent_inverse = Matrix.Identity(4)
        for modifier in obj.modifiers:
            if modifier.type == 'ARMATURE':
                modifier.object = RIG
    reset_pose()
    stations = measure_arm_limit(IDLE_ACTION)
    materials = {role: bpy.data.materials.new(name) for role,name in MATERIAL_NAME.items()}
    claimed = {
        'head': ['Head'],
        'chest': ['pelvis','spine_01','spine_02','spine_03','upperarm_l','lowerarm_l',
                  'upperarm_r','lowerarm_r'],
        'hands': ['lowerarm_l','hand_l','lowerarm_r','hand_r'] + [
            f'{digit}_0{joint}_{side}' for side in ('l','r')
            for digit in ('thumb','index','middle','ring','pinky') for joint in (1,2,3)],
        'legs': ['pelvis','thigh_l','thigh_r','calf_l','calf_r'],
        'feet': ['calf_l','foot_l','ball_l','calf_r','foot_r','ball_r'],
    }
    builders = dict(head=patterns.build_head, chest=patterns.build_chest, hands=patterns.build_hands,
                    legs=patterns.build_legs, feet=patterns.build_feet)
    strict_refs = {'head': ['Ranger_Head_SuperHero_Male'], 'chest': [], 'hands': [],
                   'legs': [], 'feet': ['Armor_Naked_Feet']}
    clearance_refs = {**strict_refs, 'chest': ['Armor_Naked_Hands'], 'hands': ['Armor_Naked_Hands']}
    problems: list[str] = []
    clearance: dict = {'rest': {}, 'idle': {}, 'idle_arm_min_x_by_z': stations}
    measured: list[dict] = []
    clearance_problems: list[str] = []
    pieces: list[bpy.types.Object] = []
    for slot in SLOTS:
        kit = builders[slot]()
        if slot == 'hands':
            cut_gloves(kit)
        piece = kit.finish(NODE_NAME[slot], materials)
        if slot == 'head':
            clearance['head_local'] = head_clearance(piece)
        slot_problems, report = clearance_report([piece], clearance_refs[slot], 'rest', strict_refs[slot])
        clearance['rest'][piece.name] = report
        measured.extend(entry for part in report.values() for entry in part.values())
        clearance_problems.extend(slot_problems)
        problems.extend(validate_piece(piece, claimed[slot]))
        triangles = sum(len(polygon.vertices) - 2 for polygon in piece.data.polygons)
        print("MS_PIECE", piece.name, "tris", triangles, "verts", len(piece.data.vertices),
              "groups", sorted(group.name for group in piece.vertex_groups))
        piece.parent = RIG
        piece.matrix_parent_inverse = Matrix.Identity(4)
        modifier = piece.modifiers.new("Armature", "ARMATURE")
        modifier.object = RIG
        modifier.use_vertex_groups = True
        pieces.append(piece)
    if problems:
        for problem in problems:
            print("MS_ERROR", problem)
        raise SystemExit("weight validation failed")

    total = sum(sum(len(polygon.vertices) - 2 for polygon in piece.data.polygons) for piece in pieces)
    print("MS_TRIS", total)
    if total > TRIANGLE_BUDGET:
        raise SystemExit(f"triangle budget exceeded: {total} > {TRIANGLE_BUDGET}")

    clearance['rest_joins'] = measure_joins()
    RIG.animation_data.action = IDLE_ACTION
    RIG.animation_data.action_slot = IDLE_ACTION.slots[0]
    bpy.context.scene.frame_set(int(0.25 * FPS))
    bpy.context.view_layer.update()
    clearance['idle_joins'] = measure_joins()
    for piece in pieces:
        slot = piece.name.split('_')[-1].lower()
        idle_problems, report = clearance_report([piece], clearance_refs[slot], 'idle', strict_refs[slot])
        clearance['idle'][piece.name] = report
        measured.extend(entry for part in report.values() for entry in part.values())
        clearance_problems.extend(idle_problems)
    clearance['idle_frame'] = int(0.25 * FPS)
    reset_pose()
    clearance["reported_intersections"] = sum(entry["intersections"] for entry in measured)
    clearance["gated_refs"] = strict_refs
    clearance["note"] = (
        "Rest and Idle_Loop. Head and bare feet are gated. The hidden arm and wrist "
        "interfaces are diagnostic only. max_depth_mm samples crossing face centres."
    )
    if clearance_problems:
        for problem in clearance_problems:
            print("MS_ERROR", problem)
        raise SystemExit("clearance validation failed")

    for surface in materials:
        bake_surface(surface)

    export(pieces)
    metadata = write_metadata(pieces, clearance)
    render_captures(metadata)
    print("MS_DONE", json.dumps({
        "triangles": metadata["total_triangles"],
        "bones": metadata["bone_count"],
        "images": metadata["embedded_images"],
        "pieces": {name: meta["triangles"] for name, meta in metadata["pieces"].items()},
    }, indent=2))


if __name__ == "__main__":
    main()
