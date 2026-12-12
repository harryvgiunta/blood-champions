"""Author the twenty forged slots. Run via python tools/build_armor.py.

Both the original full Ranger assembly and the armor-only rebuild call the
same cutter. The latter exports only this bank: the delivery step grafts it
onto the existing skin without re-sampling any of the Ranger's actions.
"""
import json
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
from armor_cut import Cut, SIDES, leg
from armor_coats import head, chest
from armor_limbs import glove_pattern, gloves, legs, feet
from prepare_cave_kit import final_material

ROOT = TOOLS.parent
WORK = ROOT / '.runtime' / 'armor'
SLOTS = ('head', 'chest', 'hands', 'legs', 'feet')
SETS = ('leather', 'mail', 'plate', 'cloth')


def materials():
    result = {}
    for key in ('leather', 'mail', 'plate', 'cloth', 'brass', 'trim'):
        maps = {channel: WORK/f'{key}_{channel}.png' for channel in ('albedo', 'normal', 'orm')}
        if not all(path.exists() for path in maps.values()):
            raise FileNotFoundError('Prepare PBR maps first: python tools/build_armor.py --paint-only')
        result[key] = final_material('M_Armor_' + key.title(), maps)
    # Each darker cut shares all three images. Multiply pigment in linear
    # space; never darken the cavity, polish or tangent normal with the dye.
    for key, source, tint in [('plate_dark', 'plate', (.17, .21, .29)),
                              ('steel_edge', 'plate', (1., .96, .84)),
                              ('leather_dark', 'leather', (.21, .17, .15)),
                              ('cloth_dark', 'cloth', (.17, .25, .41))]:
        mat = result[key] = result[source].copy()
        mat.name = 'M_Armor_' + key.title()
        tree = mat.node_tree
        socket = next(n for n in tree.nodes if n.type == 'BSDF_PRINCIPLED').inputs['Base Color']
        mix = tree.nodes.new('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.blend_type = 'MULTIPLY'
        mix.inputs[0].default_value = 1
        a, b = [s for s in mix.inputs if s.type == 'RGBA']
        b.default_value = (*tint, 1.)
        tree.links.new(socket.links[0].from_socket, a)
        tree.links.new(next(s for s in mix.outputs if s.type == 'RGBA'), socket)
    return result


def build_character_armor(rig):
    paint = materials()
    # The source Ranger jerkin included fingertips. End the sleeve inside the
    # cuff: the equipped hand (or the bare hand) supplies the fingers now.
    sleeve = bpy.data.objects['Male_Ranger_Arms'].data
    bm = bmesh.new()
    bm.from_mesh(sleeve)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if abs(v.co.x) > .653], context='VERTS')
    bm.to_mesh(sleeve)
    bm.free()
    sleeve.materials.clear()
    sleeve.materials.append(paint['cloth_dark'])
    sleeve.update()
    objects = []
    generated = {}
    pattern = glove_pattern()
    # Only the short Ranger trousers need a continuation under short boots.
    calf = Cut()
    for sign, side in SIDES:
        calf.rings('cloth_dark', leg(side),
                   [(100, 52, 49, -86, sign*91), (160, 56, 53, -78, sign*91),
                    (260, 62, 59, -64, sign*91), (370, 67, 63, -50, sign*91),
                    (470, 70, 66, -36, sign*91)], n=16)
    objects.append(calf.finish('Ranger_Base_Calf', rig, paint))
    for kind in SETS:
        generated[kind] = {}
        for slot, tailor in zip(SLOTS, (head, chest, gloves, legs, feet)):
            cut = Cut()
            if slot == 'hands':
                tailor(cut, kind, pattern)
            else:
                tailor(cut, kind)
            name = f'Armor_{kind.title()}_{slot.title()}'
            objects.append(cut.finish(name, rig, paint))
            generated[kind][slot] = [name]
    metadata = {'source': 'tools/character_armor.py', 'reproducer': 'python tools/build_armor.py',
                'blender': bpy.app.version_string, 'slots': SLOTS, 'sets': SETS, 'generated': generated}
    return objects, metadata


def export_bank():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = 'METRIC'
    bpy.ops.import_scene.gltf(filepath=str(ROOT/'assets/characters/ironwood_ranger.glb'))
    rig, = [o for o in bpy.data.objects if o.type == 'ARMATURE']
    rig.animation_data_clear()
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    for obj in list(bpy.data.objects):
        if obj.name == 'Male_Ranger_Arms':
            obj.data.materials.clear()
        elif obj != rig:
            bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.view_layer.update()
    _, meta = build_character_armor(rig)
    bpy.ops.export_scene.gltf(filepath=str(WORK/'bank.glb'), export_format='GLB',
                              export_yup=True, export_skins=True, export_animations=False,
                              export_materials='EXPORT', export_image_format='AUTO', export_tangents=True)
    (WORK/'bank.json').write_text(json.dumps(meta), encoding='utf-8')


if __name__ == '__main__':
    export_bank()
