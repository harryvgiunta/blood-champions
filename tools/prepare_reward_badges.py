"""Blender stage of icon_forge.py. Cast once; photograph the exported objects."""
import json
from math import ceil, pi, radians, sqrt
from pathlib import Path
import re
import struct
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import badge_arcana
import badge_fletching
import badge_fortune
import badge_masteries
import badge_regalia
import badge_steel
import badge_talons
import badge_vitality
import prepare_cave_kit as kit
from prepare_portal_seals import cast


CUTS = (badge_arcana, badge_steel, badge_fletching, badge_talons, badge_masteries,
        badge_vitality, badge_fortune, badge_regalia)
PITCH = 1.18


def catalogue(order):
    art = {}
    for source in CUTS:
        if source.RECIPES.keys() != source.TINTS.keys():
            raise ValueError(f'Incomplete jewel palette: {source.__name__}')
        for name, recipe in source.RECIPES.items():
            tint = source.TINTS[name]
            if name in art or not re.fullmatch('[a-fA-F0-9]{6}', tint):
                raise ValueError(f'Duplicate id or invalid tint for {name}')
            art[name] = recipe, tint
    if set(order) != set(art) or len(order) != len(art):
        raise ValueError(f'Catalogue mismatch: {set(order) ^ set(art)}')
    return art


def export(work, objects, art, seed):
    path = work / 'reward_badges.glb'
    kit.export_glb(path, objects, vertex_colours=False)
    data = path.read_bytes()
    doc = json.loads(data[20:20 + struct.unpack_from('<I', data, 12)[0]])
    material, = doc['materials']
    pbr = material['pbrMetallicRoughness']
    for item in (pbr['baseColorTexture'], pbr['metallicRoughnessTexture'],
                 material['normalTexture'], material['occlusionTexture']):
        assert 'bufferView' in doc['images'][doc['textures'][item['index']]['source']]
    badges = {}
    for node in doc['nodes']:
        name = node['name'].removeprefix('Badge_')
        primitive, = doc['meshes'][node['mesh']]['primitives']
        attributes = primitive['attributes']
        assert {'POSITION', 'TEXCOORD_0', 'TANGENT', 'NORMAL'} <= attributes.keys()
        positions = doc['accessors'][attributes['POSITION']]
        size = Vector(positions['max']) - Vector(positions['min'])
        if abs(max(size) - 1) > .0001 or min(size) < .04:
            raise ValueError(f'{name} lacks a solid metre frame: {size}')
        badges[name] = dict(tint=art[name][1], triangles=doc['accessors'][primitive['indices']]['count']//3,
                            vertices=positions['count'], size=[round(n, 5) for n in size])
    assert badges.keys() == art.keys()
    return dict(builder='python tools/icon_forge.py', seed=seed, blender=bpy.app.version_string,
                license='Original art, CC BY-NC-SA 4.0 (LICENSE.md section 3)',
                frame='Blender Z up, -Y front; Godot Y up, +Z front. Centred. Size in metres.',
                material='Portal metal, UVMap: 1024 sRGB pigment, tangent +Y normal, linear ORM. Tint is sRGB.',
                sha256=kit.sha256(path), bytes=len(data),
                triangles=sum(row['triangles'] for row in badges.values()), badges=badges)


def light_stones(material):
    # For the photograph only: light the non-metallic fourth quadrant with
    # the same per-object jewel colour that portal_metal uses in the world.
    tree = material.node_tree
    nodes, link = tree.nodes, tree.links.new
    bsdf = nodes['Principled BSDF']
    colour = bsdf.inputs['Base Color'].links[0].from_socket
    crystal = nodes.new('ShaderNodeMath')
    crystal.operation = 'LESS_THAN'
    link(bsdf.inputs['Metallic'].links[0].from_socket, crystal.inputs[0])
    crystal.inputs[1].default_value = .35
    gem = nodes.new('ShaderNodeMixRGB')
    gem.blend_type = 'MULTIPLY'
    gem.inputs[0].default_value = 1
    link(nodes.new('ShaderNodeObjectInfo').outputs['Color'], gem.inputs[1])
    grain = nodes.new('ShaderNodeRGBToBW')
    link(colour, grain.inputs[0])
    link(grain.outputs[0], gem.inputs[2])
    tint = nodes.new('ShaderNodeMixRGB')
    link(crystal.outputs[0], tint.inputs[0])
    link(colour, tint.inputs[1])
    link(gem.outputs[0], tint.inputs[2])
    link(tint.outputs[0], bsdf.inputs['Base Color'])
    link(gem.outputs[0], bsdf.inputs['Emission Color'])
    link(crystal.outputs[0], bsdf.inputs['Emission Strength'])
    nodes['Normal Map'].inputs['Strength'].default_value = .52


def photograph(work, objects, cols, rows, seed):
    scene = bpy.context.scene
    scene.cycles.seed = seed
    scene.cycles.samples = 16
    scene.cycles.max_bounces = 3
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.render.resolution_percentage = 100
    scene.render.resolution_x = 256 * cols
    scene.render.resolution_y = 256 * rows
    scene.view_settings.view_transform = 'Khronos PBR Neutral'
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value = (.14, .18, .27, 1)
    camera = bpy.data.cameras.new('Die camera')
    camera.type = 'ORTHO'
    camera.ortho_scale = cols * PITCH
    scene.camera = bpy.data.objects.new('Die camera', camera)
    scene.collection.objects.link(scene.camera)
    scene.camera.location = (0, -32, 0)
    scene.camera.rotation_euler.x = pi / 2
    # Parallel sources keep both the rims and the shadows consistent from
    # the first cell to the last. A broad window reflects in the flat cuts.
    for name, at, angle, power, rgb in (
            ('Silk', (-.69, -.68, .88), 29, 4.4, (1, .87, .69)),
            ('Window', (.15, -1, .14), 52, .55, (.88, .93, 1)),
            ('Glacier', (1, -.23, .47), 19, 3.3, (.46, .76, 1)),
            ('Hearth', (-.31, -.24, -.91), 23, 1.55, (1, .54, .22))):
        lamp = bpy.data.lights.new(name, 'SUN')
        lamp.angle, lamp.energy, lamp.color = radians(angle), power, rgb
        obj = bpy.data.objects.new(name, lamp)
        scene.collection.objects.link(obj)
        obj.rotation_euler = (-Vector(at)).to_track_quat('-Z', 'Y').to_euler()
    light_stones(objects[0].data.materials[0])
    for obj in objects:
        obj.rotation_euler = (radians(-5), 0, radians(7))
    scene.render.filepath = str(work / 'tray.png')
    bpy.ops.render.render(write_still=True)


def build(work, seed):
    order = json.loads((work / 'order.json').read_text(encoding='utf-8'))
    art = catalogue(order)
    kit.reset_scene()
    material = kit.final_material('AstralChasing', {k: work / f'seal_{k}.png' for k in ('albedo', 'normal', 'orm')})
    cols = ceil(sqrt(len(order)))
    rows = ceil(len(order) / cols)
    objects = []
    for i, name in enumerate(order):
        recipe, colour = art[name]
        obj = cast(name, recipe, material)
        obj.name = obj.data.name = 'Badge_' + name
        obj.location = ((i % cols - (cols-1)/2)*PITCH, 0, ((rows-1)/2 - i//cols)*PITCH)
        obj.color = tuple((int(colour[j:j+2], 16) / 255)**2.2 for j in (0, 2, 4)) + (1,)
        objects.append(obj)
    report = export(work, objects, art, seed)
    for i, name in enumerate(order):
        report['badges'][name]['tray'] = [256*(i % cols), 256*(i//cols)]
    (work / 'reward_badges.json').write_text(json.dumps(report), encoding='utf-8')
    photograph(work, objects, cols, rows, seed)


if __name__ == '__main__':
    directory, seed = sys.argv[sys.argv.index('--')+1:]
    build(Path(directory), int(seed))
