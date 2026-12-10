"""Author the closed acoustic tube and neutral call/echo production captures.

Blender 5.1.2, no external inputs:
  blender --background --python-exit-code 1 --python tools/prepare_sonar_ring.py -- \
    --output assets/vfx/sonar/sonar_ring.glb --preview .runtime/sonar-ring

The exported mesh is deliberately undeformed; SonarFront's shared shader supplies
radius, gentle oval/warp, attenuation and orange/emerald colour. Preview meshes
sample those same centreline and width equations, never enter the exported GLB,
and use additive transparent emission to show simultaneous incident/echo fronts.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import sys

import bpy
from mathutils import Vector

TAU = math.tau
SEGMENTS = 96
SIDES = 8
SECTION = 0.012
LAGS = (0.0, 0.11, 0.26)
STRENGTHS = (1.0, 0.43, 0.17)


def blender_point(x, y, z):
    """Godot/glTF Y-up point to Blender Z-up; the export reverses this."""
    return (x, -z, y)


def tube(name, deform=None):
    vertices, faces, uvs = [], [], []
    for i in range(SEGMENTS):
        angle = TAU * i / SEGMENTS
        for j in range(SIDES):
            section = TAU * j / SIDES
            if deform:
                x, y, z = deform(angle, section)
            else:
                radial = 1.0 + SECTION * math.cos(section)
                x, y, z = radial * math.cos(angle), radial * math.sin(angle), SECTION * math.sin(section)
            vertices.append(blender_point(x, y, z))
    for i in range(SEGMENTS):
        for j in range(SIDES):
            # Circumference tangent crossed with section tangent is outward.
            faces.append((i * SIDES + j, ((i + 1) % SEGMENTS) * SIDES + j,
                          ((i + 1) % SEGMENTS) * SIDES + (j + 1) % SIDES,
                          i * SIDES + (j + 1) % SIDES))
            uvs.extend(((i / SEGMENTS, j / SIDES), ((i + 1) / SEGMENTS, j / SIDES),
                        ((i + 1) / SEGMENTS, (j + 1) / SIDES), (i / SEGMENTS, (j + 1) / SIDES)))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    uv = mesh.uv_layers.new(name="WaveCoordinates")
    for index, value in enumerate(uvs):
        uv.data[index].uv = value
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def inspect_glb(path):
    data = path.read_bytes()
    magic, version, size = struct.unpack_from("<4sII", data)
    assert magic == b"glTF" and version == 2 and size == len(data)
    length, kind = struct.unpack_from("<II", data, 12)
    assert kind == 0x4E4F534A
    document = json.loads(data[20:20 + length])
    assert len(document["meshes"]) == 1 and not document.get("skins") and not document.get("animations")
    primitive = document["meshes"][0]["primitives"][0]
    position = document["accessors"][primitive["attributes"]["POSITION"]]
    indices = document["accessors"][primitive["indices"]]
    assert indices["count"] == SEGMENTS * SIDES * 6
    assert position["max"][2] < 0.013 and position["max"][1] > 1.0
    return {
        "vertices": position["count"], "source_vertices": SEGMENTS * SIDES,
        "triangles": indices["count"] // 3, "surfaces": 1,
        "bounds": {"min": position["min"], "max": position["max"]},
        "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data),
        "nodes": document["nodes"],
    }


def smoothstep(low, high, value):
    t = min(1.0, max(0.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def wave_point(angle, section, radius, progress, phase):
    warp = 1.0 + 0.026 * math.sin(3 * angle + phase * 1.7) + 0.017 * math.sin(5 * angle - phase * 1.1)
    width = 0.026 * (1 - progress) + 0.009 * progress
    oval = 0.96 + 0.015 * math.sin(phase * 0.8)
    return (math.cos(angle) * (radius * warp + width * math.cos(section)),
            math.sin(angle) * (radius * warp * oval + width * math.cos(section)),
            0.014 * radius * math.sin(2 * angle + phase) + width * math.sin(section))


def emission_material(name, color, strength):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    nodes.clear()
    links = material.node_tree.links

    def math_node(operation, first, second):
        node = nodes.new("ShaderNodeMath")
        node.operation = operation
        for index, value in enumerate((first, second)):
            if isinstance(value, (int, float)):
                node.inputs[index].default_value = value
            else:
                links.new(value, node.inputs[index])
        return node.outputs[0]

    geometry = nodes.new("ShaderNodeNewGeometry")
    layer = nodes.new("ShaderNodeLayerWeight")
    layer.inputs["Blend"].default_value = 0.5
    facing = math_node("SUBTRACT", 1.0, layer.outputs["Facing"])
    core = math_node("POWER", facing, 5.0)
    feather = math_node("ADD", math_node("MULTIPLY", facing, 0.07), math_node("MULTIPLY", core, 0.63))
    hot = math_node("ADD", 1.0, math_node("MULTIPLY", core, 0.45))
    amplitude = nodes.new("ShaderNodeVertexColor")
    amplitude.layer_name = "WaveAmplitude"
    value = math_node("MULTIPLY", math_node("MULTIPLY", feather, hot), amplitude.outputs["Color"])
    value = math_node("MULTIPLY", value, math_node("SUBTRACT", 1.0, geometry.outputs["Backfacing"]))
    output = nodes.new("ShaderNodeOutputMaterial")
    emission = nodes.new("ShaderNodeEmission")
    emission.inputs["Color"].default_value = (*color, 1)
    links.new(math_node("MULTIPLY", value, strength), emission.inputs["Strength"])
    transparent = nodes.new("ShaderNodeBsdfTransparent")
    add = nodes.new("ShaderNodeAddShader")
    links.new(transparent.outputs[0], add.inputs[0])
    links.new(emission.outputs[0], add.inputs[1])
    links.new(add.outputs[0], output.inputs["Surface"])
    return material


def preview_front(name, radius, energy, progress, phase, echo, center):
    color = (0.035, 1.0, 0.27) if echo else (1.0, 0.25, 0.025)
    fade = (1 - smoothstep(0.72, 1.0, progress)) * (1 - progress * 0.62)
    for index, (lag, strength) in enumerate(zip(LAGS, STRENGTHS)):
        r, p = radius * (1 - lag), phase - lag * 0.7
        obj = tube(f"{name}_{index}", lambda a, s: wave_point(a, s, r, progress, p))
        offset = lag * (0.65 + radius * 0.28)
        obj.location = blender_point(center[0], center[1], center[2] + offset)
        # Transparent additive emission leaves everything behind each tube visible.
        amplitude = obj.data.color_attributes.new(name="WaveAmplitude", type="FLOAT_COLOR", domain="POINT")
        for vertex in range(len(obj.data.vertices)):
            angle = TAU * (vertex // SIDES) / SEGMENTS
            ripple = 0.78 + 0.14 * math.sin(angle * 7 + p * 2.2) + 0.08 * math.sin(angle * 13 - p * 1.6)
            dispersion = smoothstep(0.45, 1.0, progress)
            strands = 1 - dispersion + dispersion * smoothstep(0.30, 0.84, ripple)
            amplitude.data[vertex].color = (ripple * strands,) * 3 + (1.0,)
        obj.data.materials.append(emission_material(obj.name, color, energy * strength * fade))


def render_previews(directory):
    directory.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    preview_front("OutgoingOrange", 1.22, 1.0, 0.14, 0.55, False, (-0.42, 0.02, 0.0))
    preview_front("ReturningEmerald", 1.12, 0.84, 0.18, 0.9, True, (0.42, -0.03, -0.12))
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    scene.cycles.transparent_max_bounces = 16
    scene.world.color = (0.045, 0.045, 0.045)
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.022, 0.026, 0.032, 1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
    scene.render.resolution_x, scene.render.resolution_y = 1000, 760
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0
    scene.view_settings.gamma = 1
    camera_data = bpy.data.cameras.new("NeutralCamera")
    camera = bpy.data.objects.new("NeutralCamera", camera_data)
    bpy.context.collection.objects.link(camera)
    scene.camera = camera
    camera_data.type = "ORTHO"
    camera_data.ortho_scale = 4.2
    views = {
        "call-echo-front.png": (0, -6, 0.25),
        "call-echo-oblique.png": (3.4, -5.5, 1.7),
        "call-echo-side.png": (6.0, -0.4, 0.6),
    }
    for filename, location in views.items():
        camera.location = location
        camera.rotation_euler = (Vector((0, 0, 0)) - camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(directory / filename)
        bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path("assets/vfx/sonar/sonar_ring.glb"))
    parser.add_argument("--preview", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.world = bpy.data.worlds.new("NeutralWorld")
    ring = tube("SonarRing")
    material = bpy.data.materials.new("SonarNeutral")
    material.diffuse_color = (0.8, 0.8, 0.8, 1)
    ring.data.materials.append(material)
    bpy.context.view_layer.objects.active = ring
    ring.select_set(True)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(args.output.resolve()), export_format="GLB", use_selection=True,
                              export_yup=True, export_materials="EXPORT", export_texcoords=True,
                              export_normals=True, export_animations=False, export_skins=False)
    measured = inspect_glb(args.output)
    metadata = {
        "id": "sonar_ring", "file": args.output.name,
        "author": "Harry Giunta / Ghost of the Warband (IRONWOOD)",
        "source": "Original deterministic Blender geometry; no third-party inputs",
        "source_script": "tools/prepare_sonar_ring.py", "blender_version": bpy.app.version_string,
        "license": "CC-BY-NC-SA-4.0", "units": "metres", "plane": "XY", "forward": "-Z",
        "origin": "centre of closed circular wavefront", "centreline_radius": 1.0,
        "tube_radius": SECTION, "circumference_segments": SEGMENTS, "tube_sides": SIDES,
        "uv": "U circumference, V tube section; seams at both wraps",
        "runtime": "SonarFront shared shader uses authored tube section; no texture dependencies",
        "reuse_decision": "Stock tapered_ring has 24 angular segments and triangle-atlas UVs; dedicated smooth 96-segment tube preserves a fine continuous close-up silhouette",
        "measurements": measured,
        "preview_note": "Blender geometry/overlap captures, not a Godot shader or gameplay validation",
    }
    args.output.with_suffix(".json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
    print("SONAR_RING_EXPORTED", json.dumps(measured))
    if args.preview:
        render_previews(args.preview.resolve())


if __name__ == "__main__":
    main()
