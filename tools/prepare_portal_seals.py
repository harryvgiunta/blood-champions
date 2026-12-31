"""Blender 5.1 author/export stage. Run via tools/build_portal_seals.py."""
import json
import struct
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import prepare_cave_kit as kit
import portal_rewards
import portal_relics
import portal_waymarks
from portal_metalwork import Seal


def cast(name, recipe, material):
    seal = Seal()
    recipe(seal)
    bm = seal.bm
    # Triangulate before projecting the stock, so even twisted sections get
    # non-degenerate tangent frames. Each piece has a closed back and sides.
    bm.normal_update()
    bmesh.ops.triangulate(bm, faces=list(bm.faces), quad_method='BEAUTY', ngon_method='BEAUTY')
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.normal_update()
    if any(not e.is_manifold for e in bm.edges) or any(f.calc_area() < 1e-7 for f in bm.faces):
        raise ValueError(f'{name}: open or degenerate casting')
    coords = np.array([v.co[:] for v in bm.verts])
    centre = .5*(coords.min(axis=0) + coords.max(axis=0))
    scale = 1 / np.ptp(coords[:, :2], axis=0).max()
    for v in bm.verts:
        x, y, d = (np.asarray(v.co[:]) - centre)*scale
        v.co = x, -d, y
    bm.normal_update()
    uv = bm.loops.layers.uv.new('UVMap')
    for face in bm.faces:
        cell = face.material_index
        face.material_index = 0
        # Overlaid box projections are deliberate: matching faces come from
        # the same sheet of precious metal. Leave a gutter on all four sides.
        axis = max(range(3), key=lambda i: abs(face.normal[i]))
        for loop in face.loops:
            x, y, z = loop.vert.co
            u, v = ((y,z), (x,z), (x,y))[axis]
            loop[uv].uv = (.25 + .5*(cell%2) + .46*u, .25 + .5*(cell//2) + .46*v)
    obj = kit.bm_object('Seal_' + name, bm, smooth=False)
    obj.data.materials.append(material)
    obj.data.update()
    return obj


def export(out, work, seed):
    kit.reset_scene()
    material = kit.final_material('AstralChasing', {k: work/f'seal_{k}.png' for k in ('albedo','normal','orm')})
    designs = portal_rewards.RECIPES | portal_relics.RECIPES | portal_waymarks.RECIPES
    for required in ('drowned_causeway', 'pale_gorge'):
        assert required in designs, f'missing required waymark casting: {required}'
    objects = []
    for index, (name, recipe) in enumerate(designs.items()):
        obj = cast(name, recipe, material)
        # A gallery in the authored scene, individual centred meshes in game.
        obj.location = ((index%7 - 3)*1.35, 0, (1-index//7)*1.35)
        objects.append(obj)
    glb = out/'portal_seals.glb'
    kit.export_glb(glb, objects, vertex_colours=False)
    # Record the delivered mesh counts (including UV and hard-edge splits),
    # not the lower vertex count of the editable Blender geometry.
    data = glb.read_bytes()
    doc = json.loads(data[20:20+struct.unpack_from('<I', data, 12)[0]])
    pbr = doc['materials'][0]
    for ref in (pbr['normalTexture'], pbr['occlusionTexture'], pbr['pbrMetallicRoughness']['baseColorTexture'],
                pbr['pbrMetallicRoughness']['metallicRoughnessTexture']):
        assert 'bufferView' in doc['images'][doc['textures'][ref['index']]['source']]
    report = {
        'builder': 'python tools/build_portal_seals.py', 'seed': seed, 'blender': bpy.app.version_string,
        'license': 'Original art, CC BY-NC-SA 4.0 (LICENSE.md section 3)',
        'frame': 'Blender Z up, -Y front; Godot Y up, +Z front. Centred pivot, 1 metre longest portrait axis.',
        'material': 'AstralChasing, UVMap, 1024 square sRGB pigment, tangent +Y normal, linear ORM',
        'tempest': '768 square, linear RGBA: cloud density, leading edge, dust, lightning',
        'tempest_sha256': kit.sha256(out/'portal_tempest.png'),
        'sha256': kit.sha256(glb), 'bytes': len(data), 'triangles': 0, 'seals': {},
    }
    for node in doc['nodes']:
        primitive, = doc['meshes'][node['mesh']]['primitives']
        attributes = primitive['attributes']
        assert {'TEXCOORD_0', 'NORMAL', 'TANGENT'} <= attributes.keys()
        bounds = doc['accessors'][attributes['POSITION']]
        depth = bounds['max'][2] - bounds['min'][2]
        assert 0.10 < depth < 0.65, f"{node['name']}: depth {depth:.4f} outside (0.10, 0.65)"
        tris = doc['accessors'][primitive['indices']]['count'] // 3
        report['triangles'] += tris
        report['seals'][node['name']] = {'vertices': bounds['count'], 'triangles': tris,
            'min': [round(v, 5) for v in bounds['min']], 'max': [round(v, 5) for v in bounds['max']]}
        print(f"{node['name']:<22} {tris:5d} tris, depth {depth:.3f} m")
    (out/'portal_seals.json').write_text(json.dumps(report, indent=1) + '\n', encoding='utf-8')


if __name__ == '__main__':
    target, scratch, seed = sys.argv[sys.argv.index('--')+1:]
    export(Path(target), Path(scratch), int(seed))
