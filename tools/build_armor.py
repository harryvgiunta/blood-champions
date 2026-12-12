"""Rebuild Ranger armor without re-exporting the face, bind or actions.

python tools/build_armor.py                         # four forged sets
python tools/build_armor.py --paint-only            # before prepare_character.py
python tools/build_makeshift_armor.py               # the external salvage set

Requires Python with NumPy/Pillow/SciPy, Blender 5.1 (IRONWOOD_BLENDER), and the
checked-in Ranger and unarmored GLBs. Never needs the old download workspace.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import subprocess

import numpy as np

from armor_paint import maps
from build_makeshift_armor import blender_path
from glb_animation_merge import read_glb, write_glb

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / '.runtime' / 'armor'
RANGER = ROOT / 'assets/characters/ironwood_ranger.glb'


def paint():
    WORK.mkdir(parents=True, exist_ok=True)
    for key, albedo, normal, orm in maps():
        for channel, image in [('albedo', albedo), ('normal', normal), ('orm', orm)]:
            image.save(WORK / f'{key}_{channel}.png')


def merge(base, bank):
    """Copy only live data. Don't accumulate last generation's maps or geometry.

    The bank owns the new surfaces. Keep every other byte stream, including
    joint matrices and animation samplers, directly from the shipping file.
    Animation exporters expect Blender's alphabetic skinned-child order.
    """
    doc, source = base
    result, packed = bank
    if doc['samplers'] != result['samplers']:
        raise ValueError('Expected the same repeating glTF sampler on both files')
    def joints(d):
        return [d['nodes'][i]['name'] for i in d['skins'][0]['joints']]
    if joints(doc) != joints(result) or len(joints(doc)) != 65:
        raise ValueError('Armor joint palette differs from the Ranger')
    # Reuse the bank's inverse-bind slot, but keep the precise source values.
    # A second Blender import/export would round rest rotations.
    old_ibm = doc['skins'][0]['inverseBindMatrices']
    new_ibm = result['skins'][0]['inverseBindMatrices']
    old_view = doc['bufferViews'][doc['accessors'][old_ibm]['bufferView']]
    new_view = result['bufferViews'][result['accessors'][new_ibm]['bufferView']]
    start = old_view.get('byteOffset', 0)
    end = new_view.get('byteOffset', 0)
    if old_view['byteLength'] != new_view['byteLength']:
        raise ValueError('Incompatible bind table')
    packed[end:end+new_view['byteLength']] = source[start:start+old_view['byteLength']]
    refs = {kind: {} for kind in ['accessors', 'bufferViews', 'materials', 'textures', 'images']}

    def transfer(kind, i):
        known = refs[kind]
        if i in known:
            return known[i]
        item = doc[kind][i]
        if kind in ('images', 'accessors'):
            item['bufferView'] = transfer('bufferViews', item['bufferView'])
        elif kind == 'bufferViews':
            offset = item.get('byteOffset', 0)
            packed.extend(b'\0' * (-len(packed) % 4))
            item['byteOffset'] = len(packed)
            packed.extend(memoryview(source)[offset:offset+item['byteLength']])
        elif kind == 'textures':
            item['source'] = transfer('images', item['source'])
        elif kind == 'materials':
            for group in (item, item['pbrMetallicRoughness']):
                for key, texture in group.items():
                    if key.endswith('Texture'):
                        texture['index'] = transfer('textures', texture['index'])
        known[i] = len(result[kind])
        result[kind].append(item)
        return known[i]

    new = {n['name']: n for n in result['nodes'] if 'mesh' in n}
    old = {n['name']: n for n in doc['nodes'] if 'mesh' in n}
    for name, node in old.items():
        if name in new:
            continue
        if name.startswith('Armor_'):
            raise ValueError(f'Missing new garment: {name}')
        mesh = doc['meshes'][node['mesh']]
        for prim in mesh['primitives']:
            prim['indices'] = transfer('accessors', prim['indices'])
            prim['attributes'] = {k: transfer('accessors', i) for k, i in prim['attributes'].items()}
            prim['material'] = transfer('materials', prim['material'])
        node['mesh'] = len(result['meshes'])
        result['meshes'].append(mesh)
        new[name] = node
    # The Ranger's hierarchy is the joint/socket prefix, its contiguous
    # skinned children and finally Armature. No target inside that prefix moves.
    prefix = len(doc['nodes']) - len(old) - 1
    armature = doc['nodes'][-1]
    if armature['name'] != 'Armature' or any('mesh' not in n for n in doc['nodes'][prefix:-1]):
        raise ValueError('Unexpected Ranger node layout')
    armature['children'] = list(range(prefix, prefix+len(new))) + [i for i in armature['children'] if i < prefix]
    result['nodes'] = doc['nodes'][:prefix] + [new[key] for key in sorted(new)] + [armature]
    result['scenes'] = doc['scenes']
    result['scenes'][doc['scene']]['nodes'] = [len(result['nodes'])-1]
    result['scene'] = doc['scene']
    result['skins'] = doc['skins']
    result['skins'][0]['inverseBindMatrices'] = new_ibm
    result['animations'] = doc['animations']
    for clip in result['animations']:
        if any(ch['target']['node'] >= prefix for ch in clip['channels']):
            raise ValueError(f"Non-skeleton action: {clip['name']}")
        for sampler in clip['samplers']:
            for key in ('input', 'output'):
                sampler[key] = transfer('accessors', sampler[key])
    return result, packed


def measure(doc, buf, meta):
    pieces = {}
    for node in doc['nodes']:
        if 'mesh' not in node or not (node['name'].startswith(('Armor_', 'Male_Ranger_'))
                                      or node['name'] == 'Ranger_Base_Calf'):
            continue
        mesh = doc['meshes'][node['mesh']]
        verts, triangles, bounds = 0, 0, []
        for p in mesh['primitives']:
            attrs = p['attributes']
            position = doc['accessors'][attrs['POSITION']]
            bounds.append([position['min'], position['max']])
            verts += position['count']
            triangles += doc['accessors'][p['indices']]['count']//3
            if not node['name'].startswith('Armor_'):
                continue
            mat = doc['materials'][p['material']]
            mr = mat['pbrMetallicRoughness']
            if mat['name'].endswith('_Dark') and 'baseColorFactor' not in mr:
                raise ValueError(f"Lost lining tint on {mat['name']}")
            if not {'TEXCOORD_0', 'TANGENT', 'WEIGHTS_0', 'JOINTS_0'} <= attrs.keys() or not (
                    mat['occlusionTexture']['index'] == mr['metallicRoughnessTexture']['index']
                    and 'baseColorTexture' in mr and 'normalTexture' in mat):
                raise ValueError(f"Incomplete PBR or skin on {node['name']}")
            w = doc['accessors'][attrs['WEIGHTS_0']]
            view = doc['bufferViews'][w['bufferView']]
            skin = np.frombuffer(buf, '<f4', w['count']*4, view.get('byteOffset', 0)).reshape(-1, 4)
            if not np.allclose(skin.sum(axis=1), 1, atol=.0001):
                raise ValueError(f"Invalid skin: {node['name']}")
        pieces[node['name']] = {'triangles': triangles, 'vertices': verts, 'surfaces': len(bounds),
                                'bounds_m': np.round([np.min(bounds, axis=(0, 1)),
                                                      np.max(bounds, axis=(0, 1))], 5).tolist()}
    meta['pieces'] = pieces
    meta['maps'] = '1024 square (trim 1024x128); sRGB pigment, tangent +Y normal, linear R occlusion G roughness B metal'
    meta['glove_last_sha256'] = hashlib.sha256((RANGER.parent/'armor/ironwood_naked.glb').read_bytes()).hexdigest()
    for kind in meta['sets']:
        group = [p for k, p in pieces.items() if k.startswith('Armor_'+kind.title()+'_') or
                 (kind == 'leather' and not k.startswith('Armor_'))]
        print(kind, {key: sum(p[key] for p in group) for key in ('triangles', 'vertices', 'surfaces')})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--paint-only', action='store_true')
    args = parser.parse_args()
    paint()
    if args.paint_only:
        return
    subprocess.run([str(blender_path()), '--background', '--factory-startup', '--python-exit-code', '1',
                    '--python', str(ROOT/'tools/character_armor.py')], cwd=ROOT, check=True)
    meta = json.loads((WORK/'bank.json').read_text(encoding='utf-8'))
    doc, buf = merge(read_glb(RANGER), read_glb(WORK/'bank.glb'))
    measure(doc, buf, meta)
    output = WORK/RANGER.name
    write_glb(output, doc, buf)
    profile = RANGER.with_suffix('.json')
    data = json.loads(profile.read_text(encoding='utf-8'))
    data['asset'] = RANGER.name
    data['armor'] = meta
    output.replace(RANGER)
    profile.write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')
    print(f"RANGER_ARMOR {len(doc['images'])} embedded maps, {len(doc['animations'])} original actions")


if __name__ == '__main__':
    main()
