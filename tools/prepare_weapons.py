"""Rebuild original hand models and shared PBR atlas: python tools/prepare_weapons.py

Requires Python 3, NumPy and Pillow. After Godot import, bake_armory_hands.gd
and bake_armory_goods.gd project the live geometry into the display libraries.
"""
from hashlib import sha256
import json
from pathlib import Path

import numpy as np

from glb_animation_merge import write_glb
import weapon_blades
import weapon_crests
import weapon_fletching
from weapon_mesh import Mesh
from weapon_paint import FIELDS, atlas

OUT = Path(__file__).resolve().parents[1] / 'assets' / 'props' / 'weapons'


def flexible_parts(make):
    # Each segment is a metre long in the art bank. The draw solver supplies
    # its length, angle and radial taper. Chamfered laminations run along both
    # edges. One material per section so the whole bend is one batched draw.
    for name, outer, belly, stripe, depth, breadth in [
        ('bow_short', 'ash', 'oak', 'bone', .016, .024),
        ('bow_recurve', 'teal', 'ash', 'bone', .017, .029),
        ('bow_long', 'oak', 'red', 'ash', .019, .027),
        ('xbow_heavy', 'iron', 'steel', 'brass', .017, .025),
        ('xbow_auto', 'iron', 'steel', 'edge', .012, .016),
        ('bow_twig', 'bark', 'ash', 'char', .011, .015),
    ]:
        m = make(name + '_limb')
        # A tiny scarf beyond the end planes closes the outside of a bent
        # joint. The midline (not the lip) terminates on the animation knot.
        profile = [(-1,-.65),(-.91,-.88),(-.64,-1),(-.38,-1),(.46,-1),(.79,-.92),
                   (1,-.66),(1,.66),(.79,.92),(.46,1),(-.38,1),(-.64,1),(-.91,.88),(-1,.65)]
        grain = [outer,outer,stripe,outer,belly,belly,belly,belly,belly,outer,stripe,outer,outer,outer]
        ring = [(x*depth, z*breadth) for x,z in profile]
        taper = .945 if name.startswith('bow') else .93
        base = [(x, -.5-.04*abs(x/depth), z) for x,z in ring]
        tip = [(x*taper, .5+.04*abs(x/depth), z*taper) for x,z in ring]
        for i, mat in enumerate(grain):
            j = (i+1) % len(ring)
            m.face(mat,[base[i],tip[i],tip[j],base[j]],[(0.,.1),(0.,.9),(.5,.9),(.5,.1)])
        m.face(outer,base)
        m.face(belly,tip[::-1])
    m = make('string')
    m.tube('cord',[(0,-.5,0),(0,.5,0)],.00245,8)
    for start, end in [(-.5,-.455),(.422,.5)]:
        m.tube('char',[(0,start,0),(0,end,0)],.0034,8)
        for y in (start+.004,end-.007):
            m.tube('red',[(0,y,0),(0,y+.003,0)],.0036,8)


def material(name):
    pbr = {'baseColorTexture': {'index': 0}, 'metallicRoughnessTexture': {'index': 1},
           'metallicFactor': 1 if name == 'Metal' else 0}
    result = {'name': name, 'pbrMetallicRoughness': pbr, 'occlusionTexture': {'index': 1},
              'normalTexture': {'index': 2, 'scale': .78}}
    if name == 'Ember':
        result.update(emissiveTexture={'index': 0}, emissiveFactor=[1, .8, .54])
    return result


def prepare():
    models = {}

    def make(name):
        if name in models:
            raise ValueError('Duplicate hand model ' + name)
        models[name] = Mesh()
        return models[name]

    for recipe in (weapon_blades.build, weapon_crests.build, weapon_fletching.build, flexible_parts):
        recipe(make)
    # PNGs are external on purpose: the armory bakes, loot and every equipped
    # piece can reference the same imported textures instead of embedding copies.
    names = ['Organic','Metal','Ember']
    maps = ['armory_albedo.png','armory_orm.png','armory_normal.png']
    doc = {'asset': {'version': '2.0', 'generator': 'Ironwood / prepare_weapons.py'},
           'scene': 0, 'scenes': [{'name':'Armory','nodes':list(range(len(models)))}],
           'images': [{'uri': image} for image in maps], 'textures': [{'source': i} for i in range(3)],
           'materials': [material(name) for name in names], 'nodes': [], 'meshes': [],
           'buffers': [{}], 'bufferViews': [], 'accessors': []}
    binary = bytearray()

    def accessor(values, dim, indices=False, bounds=False):
        a = np.ascontiguousarray(values, dtype='<u2' if indices else '<f4')
        binary.extend(b'\0' * (-len(binary) % 4))
        doc['bufferViews'].append({'buffer':0, 'byteOffset':len(binary), 'byteLength':a.nbytes,
                                   'target':34963 if indices else 34962})
        binary.extend(a.tobytes())
        entry = {'bufferView':len(doc['bufferViews'])-1, 'componentType':5123 if indices else 5126,
                 'type':dim, 'count':len(a)}
        if bounds:
            entry.update(min=a.min(axis=0).tolist(), max=a.max(axis=0).tolist())
        doc['accessors'].append(entry)
        return len(doc['accessors'])-1

    info = {'license':'CC BY-NC-SA 4.0; LICENSE.md section 3',
            'source':'Original procedural art: tools/prepare_weapons.py, weapon_{mesh,blades,crests,fletching,paint}.py',
            'units':'metres, +Y up, -Z forward, hand socket origin. Shields normalized to 0.36 m radius; '
                    'limbs and cords along +Y between y=-0.5 and +0.5; caps and winches in joint space.',
            'maps':'2048 square: sRGB pigment; linear occlusion/roughness/metallic; OpenGL tangent normal',
            'swatches':FIELDS, 'meshes':{}}
    for name, mesh in models.items():
        primitives, bounds = [], []
        triangles = vertices = 0
        for finish, part in mesh.surfaces.items():
            data = np.array(list(part.vertices))
            idx = np.array(part.indices).reshape(-1,3)
            if not np.isfinite(data).all() or len(data) > 65535:
                raise ValueError(f'{name}: invalid vertex stream')
            a,b,c = data[idx,:3].transpose(1,0,2)
            # Omit collapsed triangles at converging bevels and cap corners.
            idx = idx[np.linalg.norm(np.cross(b-a, c-a), axis=1) > 1.e-11]
            if (np.linalg.norm(data[idx,3:6], axis=2) < .99).any():
                raise ValueError(f'{name}/{finish}: missing surface normal')
            attrs = {'POSITION':accessor(data[:,:3],'VEC3',bounds=True),
                     'NORMAL':accessor(data[:,3:6],'VEC3'), 'TEXCOORD_0':accessor(data[:,6:8],'VEC2'),
                     'COLOR_0':accessor(data[:,8:11],'VEC3')}
            primitives.append({'attributes':attrs, 'material':names.index(finish),
                               'indices':accessor(idx.ravel(),'SCALAR',indices=True)})
            vertices += len(data)
            triangles += len(idx)
            bounds.extend((data[:,:3].min(axis=0), data[:,:3].max(axis=0)))
        doc['nodes'].append({'name':name, 'mesh':len(doc['meshes'])})
        doc['meshes'].append({'name':name,'primitives':primitives})
        lo, hi = np.min(bounds,axis=0).round(6), np.max(bounds,axis=0).round(6)
        info['meshes'][name] = {'vertices':vertices, 'triangles':triangles, 'materials':list(mesh.surfaces),
                                'min':lo.tolist(), 'max':hi.tolist()}
        print(f'{name:22} {triangles:5} triangles  {lo} .. {hi}')
    OUT.mkdir(parents=True,exist_ok=True)
    for image, path in zip(atlas(), maps):
        image.save(OUT / path)
    write_glb(OUT/'armory.glb', doc, binary)
    info['sha256'] = {f:sha256((OUT/f).read_bytes()).hexdigest() for f in maps+['armory.glb']}
    (OUT/'armory.json').write_text(json.dumps(info,indent=2)+'\n',encoding='utf-8')


if __name__ == '__main__':
    prepare()
