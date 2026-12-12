"""Grow skinned, masked fibre ribbons on the exported native mobs (NumPy/Pillow).

python tools/mob_groom.py                 # also works from the shipped GLBs
Then refit the two devils with prepare_devil_skins.py and bake sever_inputs.

Like the ranger's groom this operates in glTF metres, without a Blender
round-trip of the baked skeleton or motion. The succubus has one shared
scalp survey for her horn sockets and hair. No runtime generator.
"""
from __future__ import annotations

import argparse
import io
import json
from pathlib import Path
from types import SimpleNamespace

import numpy as np
from PIL import Image

from glb_animation_merge import read_glb, write_glb
from prepare_warband_looks import Blob, COMPONENT, accessor_data
from scalp_groom import Scalp, add_patch, bundle, clear_sheet, ease, unit

ROOT = Path(__file__).resolve().parents[1] / 'assets/characters'
# Diffuse mid-shaft pigment in sRGB, not a tint on the bleached tips.
RECIPES = {
    'succubus': ('devils', 'Groom_Succubus', [46, 29, 43], 1752),
    'hell_goat': ('devils', 'Groom_HellGoat', [50, 46, 45], 3318),
    'screech_bat': ('flying', 'Groom_ScreechBat', [37, 35, 43], 5942),
}
SIZE = 512


def maps(pigment, mane, rng):
    """Continuous undercoat above, eight ragged, split-ended skeins below."""
    v, u = (np.indices((SIZE, SIZE)) + .5) / SIZE
    t = np.clip((v-.29)/.69, 0, 1)

    def noise(x, count):
        values = rng.uniform(-1, 1, count)
        i = np.floor(x*count).astype(int)
        f = ease(0, 1, x*count-i)
        return values[i % count]*(1-f) + values[(i+1) % count]*f

    # Correlated bend between adjacent hairs; fine breakup between siblings.
    x = u + .003*np.sin(38*u+5*v) + .002*np.cos(69*u-7*v)
    group = noise(x, 34)
    fibre = noise(x+.001*np.cos(98*u+8*v), 202)
    fine = np.cos(2*np.pi*(149*x+.21*fibre))
    height = .40*group + .50*fibre + .22*fine
    value = (1+.29*group+.29*fibre+.13*fine) * (.80+.25*ease(0, .52, v)+.22*t)
    span = np.abs((u*8 % 1)*2-1)
    fringe = .90-.24*span**2+.13*noise(x, 65)+.085*fibre
    alpha = (1-ease(fringe-.016, fringe+.016, t)) * (1-ease(.80+.10*fibre, .98, span))
    alpha = np.where(v < .27, 1, alpha)
    rgb = value[..., None]*np.array(pigment)/255
    du = (np.roll(height, 1, 1)-np.roll(height, -1, 1))*.41
    dv = np.gradient(height, axis=0)*.72
    normal = .5+.5*unit(np.stack([du, dv, np.ones_like(du)], -1))
    rough = (.57 if mane else .78)-.13*height
    return (np.dstack([rgb, alpha]), normal, np.dstack([np.ones_like(u), rough, np.zeros_like(u)]))


class Ribbons:
    """Share the scalp builder's curved patch topology and smoothed edge normals."""
    def __init__(self):
        self.pos, self.normals, self.uv, self.tri = [], [], [], []
        self.count = 0

    def add(self, p, n, uv):
        self.pos.append(p)
        self.normals.append(n)
        self.uv.append(uv)
        self.count += len(p)
        return self.count-len(p)

    def arrays(self, joints, weights):
        return dict(POSITION=np.concatenate(self.pos), NORMAL=np.concatenate(self.normals),
                    TEXCOORD_0=np.concatenate(self.uv), JOINTS_0=joints.astype(np.uint8),
                    WEIGHTS_0=weights), np.concatenate(self.tri).astype(np.uint16).ravel()


def skein(w, t, slot):
    return np.stack([(slot+.5+.49*w)/8, .30+.68*t], -1)


def _sweep(builder, profile, sides, scalp=None):
    """A closed, mirrored pair in scalp space. Stations and radii in mm."""
    centre, radius = profile[:, :3] * .001, profile[:, 3] * .001
    axis = unit(np.gradient(centre, axis=0))
    # Carry the same section round the hook. A new up-vector at each
    # station would turn the grain over when the tip comes upright.
    right = np.empty_like(axis)
    u = np.array([1., 0., 0.])
    for i, tangent in enumerate(axis):
        u = unit(u - (u @ tangent) * tangent)
        right[i] = u
    theta = np.linspace(0, 2*np.pi, sides + 1)[None, :, None]
    outward = (right[:, None] * np.cos(theta)
               + np.cross(axis, right)[:, None] * np.sin(theta))
    points = centre[:, None] + outward * radius[:, None, None]
    if scalp is not None:
        # The lower annulus must be *inside skin all the way round*, even
        # with the hair hidden. Follow the local curvature up to the lip.
        rays = unit(points[:3] - scalp.origin)
        depth = np.array([-.014, -.009, .004])[:, None]
        points[:3] = scalp.origin + rays * (scalp.radius(rays) + depth)[..., None]
    # Zero-radius poles close both ends. add_patch drops the collapsed
    # half-quads, leaving fans with their own normals and a split UV seam.
    outward[0], outward[-1] = -axis[0], axis[-1]
    distance = np.r_[0., np.cumsum(np.linalg.norm(np.diff(centre, axis=0), axis=1))]
    uv = np.stack(np.meshgrid(np.linspace(0, 1, sides + 1), .23 + .59*distance/distance[-1]), -1)
    for side in (-1, 1):
        turn = np.array([side, 1., -1.])  # glTF faces -Z
        add_patch(builder, points*turn, outward*turn, uv, .78)


def _crown(scalp, socket, head):
    # Short ridged collar above the temple; open out, sweep back and
    # turn the fine tips in. Keep the middle part and the brows visible.
    horns = np.array([
        [-8,-12,-5,0], [-5,-7,-3,22], [2,3,1,29], [7,10,3,30],
        [10,14,4,31], [12,17,4.5,29], [14,20,5,26], [17,24,5.3,27],
        [20,29,5,25], [24,35,4,24], [28,41,2,24.5], [32,47,-1,22],
        [38,56,-6,21], [44,65,-13,20], [51,75,-23,18.5], [58,86,-36,17],
        [63,98,-51,15], [66,111,-67,13], [65,124,-83,11], [61,137,-98,9],
        [54,150,-111,7], [46,163,-120,5], [39,176,-125,2.7], [35,190,-127,0],
    ], dtype=float)
    horns[:, :3] += socket * 1000
    builder = Ribbons()
    _sweep(builder, horns, 20, scalp)
    # The old fangs sat in front of the cheeks. Bury the root in the
    # upper lip, then let only the taper pass over the lower lip.
    _sweep(builder, np.array([[14,1594,81,0], [14,1592,82,3.2], [14,1587,87,3.5],
                              [14,1583,90,2.9], [13.8,1578,91,1.6], [13,1574,90,0]]), 10)
    joints = np.zeros((builder.count, 4), int)
    joints[:, 0] = head
    weights = np.zeros_like(joints, float)
    weights[:, 0] = 1
    return builder.arrays(joints, weights)


def _replace_head_keratin(doc, binary, head, crown):
    """Keep one material/draw and preserve the existing claws and tail."""
    prim = next(p for p in doc['meshes'][0]['primitives']
                if doc['materials'][p['material']]['name'] == 'Horn_Succubus')
    attrs = prim['attributes']
    keep = accessor_data(doc, binary, attrs['JOINTS_0'])[:, 0] != head
    old = accessor_data(doc, binary, prim['indices']).reshape(-1, 3)
    remap = np.cumsum(keep) - 1
    new, indices = crown
    indices = np.r_[remap[old[keep[old].all(axis=1)]].ravel(), indices + keep.sum()]
    # The Blender exporter gives each stream its own packed buffer view.
    # Replace those views, never import/export the six animation tracks.
    payloads = {}
    for key, index in {**attrs, 'indices': prim['indices']}.items():
        acc = doc['accessors'][index]
        view = doc['bufferViews'][acc['bufferView']]
        if 'byteStride' in view or acc.get('byteOffset', 0):
            raise ValueError('Expected packed keratin streams')
        dtype = COMPONENT[acc['componentType']]
        if key == 'indices':
            data = indices.astype(dtype)
        else:
            values = np.frombuffer(binary, dtype, view['byteLength']//np.dtype(dtype).itemsize,
                                   view['byteOffset']).reshape(len(keep), -1)
            if key in new:
                extension = new[key].astype(dtype, copy=False)
            else:
                # Extra UV and colour layers inherited from the joined body
                # are constant on the keratin surface.
                if not np.all(values == values[0]):
                    raise ValueError('Unexpected keratin channel: ' + key)
                extension = np.broadcast_to(values[0], (len(new['POSITION']), values.shape[1]))
            data = np.concatenate([values[keep], extension])
            if key == 'POSITION':
                acc.update(min=data.min(0).tolist(), max=data.max(0).tolist())
        acc['count'] = len(data)
        payloads[acc['bufferView']] = data.tobytes()
    # Preserve unrelated views byte-for-byte, including alignment padding.
    result = bytearray()
    cursor = 0
    for i, view in sorted(enumerate(doc['bufferViews']), key=lambda item: item[1].get('byteOffset', 0)):
        offset = view.get('byteOffset', 0)
        view['byteOffset'] = offset + len(result) - cursor
        if i not in payloads:
            continue
        result.extend(memoryview(binary)[cursor:offset])
        result.extend(payloads[i])
        cursor = offset + view['byteLength']
        result.extend(bytes((view['byteLength'] - len(payloads[i])) % 4))
        view['byteLength'] = len(payloads[i])
    result.extend(memoryview(binary)[cursor:])
    return result


def mane(a, tri, bones, rng):
    # The female source faces -Z. Rotate to the ranger groom's +Z, then back.
    turn = np.array([-1., 1., -1.])
    # This is the full body surface. Exclude the outstretched arms, which
    # otherwise win the outermost hit for rays passing through the temples.
    tri = tri[(np.abs(a['POSITION'][tri, 0]) < .13).all(axis=1)]
    head = SimpleNamespace(eye_centre=[0, 1.656, 0], part={'head': {'indices': tri}})
    scalp = Scalp(head, a['POSITION']*turn, {'name': 'Succubus'})
    axis = unit(np.array([.56, .78, .49]))
    socket = scalp.origin + axis * scalp.radius(axis)
    scalp_pos = Ribbons()

    def guide(phi, v):
        # Part just left of centre; swing the fringe around the temples and
        # take the long sections behind the ears, clear of the arched brows.
        s = np.minimum(v, 1.)
        angle = phi + .32*np.sin(np.pi*s) + .055*np.sin(5*phi+3*s)*s
        f = np.cos(angle)
        side = 1-ease(.35, .83, f)
        hem = .058-.070*side-.012*ease(.05, .8, -f)
        hem -= .009*np.exp(-((np.sin(angle)+.30)/.27)**2)*ease(.4,.8,f)
        bound = unit(np.stack([.074*np.sin(angle), hem-.014, .093*f], -1))
        root = unit(np.stack([-.17+.046*np.cos(phi), np.ones_like(phi), .47*np.cos(phi)-.1], -1))
        arc = np.arccos(np.clip((root*bound).sum(-1), -.99999, .99999))
        d = unit(root*np.sin((1-s)*arc)[...,None]+bound*np.sin(s*arc)[...,None])
        seat = scalp.origin + scalp.radius(d)[...,None]*d
        fall = np.maximum(0, v-1.)
        lift = (.004+.013*ease(0,.22,s))*(1-.79*ease(.76,1,s)*(1-side))
        lift += side*.008*ease(.62,1,s)+.002*np.sin(22*bundle(phi,s))*s
        # Part the locks at both sockets. The support sheet stays intact
        # underneath the buried roots; the exposed collar clears the hair.
        temple = seat.copy()
        temple[..., 0] = abs(temple[..., 0])
        lift *= .16 + .84 * ease(.023, .043, np.linalg.norm(temple - socket, axis=-1))
        p = seat + d*lift[...,None]
        p[...,1] -= .178*fall
        p[...,0] += .010*np.sin(np.pi*fall*2.2)*np.sin(angle)
        p[...,2] -= fall*(.040+.027*np.sin(phi*5+fall*6))
        return p, d

    phi, v = np.meshgrid(np.linspace(-np.pi,np.pi,89), np.linspace(0,1,19))
    base, normal = guide(phi,v)
    clearance = clear_sheet(scalp, base)
    uv = np.stack([bundle(phi,v)/np.pi,.012+.235*v], -1)
    add_patch(scalp_pos, base*turn, normal*turn, uv, .52)
    t,w = np.meshgrid(np.linspace(0,1,13), np.linspace(-1,1,4), indexing='ij')
    for i in range(104):
        mid = np.pi*((i*.618034 % 1)*2-1)
        long = 1-ease(.30,.73,np.cos(mid))
        start = rng.uniform(.02,.55)
        end = .99+long*rng.uniform(.42,.86) if i%3 else rng.uniform(.70,1.05)
        section = start+(end-start)*t
        width = rng.uniform(.066,.144)*(.85+.15*np.sin(np.pi*t)-.42*t**4)
        drift = rng.uniform(-.15,.15)*np.sin(4*t) + .056*np.sin(7*t+mid*5)
        p, n = guide(mid+drift+w*width, section)
        p += n*((.002+.006*(1-w*w))*np.sin(np.pi*t)+.001-.002*(1-t)**4)[...,None]
        add_patch(scalp_pos, p*turn, n*turn, skein(w,t,i%8), .65)
    head = bones.index('Head')
    joints = np.zeros((scalp_pos.count, 4), int)
    joints[:, 0] = head
    weights = np.zeros_like(joints, float)
    weights[:, 0] = 1
    details = {'locks': 104, 'support_clearance_mm': clearance,
               'horn_socket_m': (socket * [1, 1, -1]).round(6).tolist()}
    return scalp_pos.arrays(joints, weights), details, _crown(scalp, socket, head)


def coat(a, tri, bones, rng, bat):
    """Area-stratified roots; interpolate the actual joint weights at each seat."""
    points = a['POSITION'][tri].astype(float)
    x,y,z = points.mean(axis=1).T
    if bat:
        # Stop at the lip/muzzle, leave the ear rims and wing struts bare.
        mask = (abs(x)<.226)&(y>.25)&(y<.846)&(z>-.175)&((y<.55)|(z>-.132)|(abs(x)>.116))
        density = mask*(1.+1.25*(y>.61))
        count = 454
    else:
        mask = (y>.255)&(y<1.692)&(abs(x)<.716)
        density = mask*(1.+1.8*((y>1.395)&(abs(x)<.32))+.75*(y<.54))
        count = 878
    area = np.linalg.norm(np.cross(points[:,1]-points[:,0],points[:,2]-points[:,0]),axis=1)
    cdf = np.cumsum(density*area)
    chosen = tri[np.searchsorted(cdf, (np.arange(count)+rng.random(count))*cdf[-1]/count)]
    bary = rng.dirichlet([1,1,1],count)
    root = (a['POSITION'][chosen]*bary[...,None]).sum(1)
    normal = unit((a['NORMAL'][chosen]*bary[...,None]).sum(1))
    weights = np.zeros((count,len(bones)))
    np.add.at(weights, (np.arange(count)[:,None,None],a['JOINTS_0'][chosen]),
              a['WEIGHTS_0'][chosen]*bary[...,None])
    joints = np.argsort(-weights,axis=1)[:,:4]
    weights = np.take_along_axis(weights,joints,axis=1)
    weights /= weights.sum(axis=1,keepdims=True)

    x,y,z = root.T
    if bat:
        cheek = ease(.55,.70,y)
        comb = np.column_stack([x*(1+4*cheek), -1+.64*cheek, .17+.74*cheek])
        length = .061+.026*cheek
    else:
        arm = ease(.18,.32,abs(x))*ease(1.32,1.48,y)
        ruff = ease(1.31,1.58,y)*(1-arm)
        comb = np.column_stack([arm*np.sign(x)+x*.38, -1+.80*arm, .17+z*1.6])
        length = .091+.064*ruff+.025*(y<.51)
    length *= rng.uniform(.75,1.23,count)
    comb += rng.normal(0,.095,comb.shape)
    along = unit(comb-normal*(normal*comb).sum(axis=1,keepdims=True))
    across = unit(np.cross(normal,along))
    b = Ribbons()
    t,w = np.meshgrid(np.linspace(0,1,4),[-1,0,1],indexing='ij')
    for i in range(count):
        # The ribbon springs from just inside the hide and curls back at the
        # ends. Bending across its width rounds the highlight along each lock.
        rise = (.28+.06*rng.random())*np.sin(2.55*t)-.030-.055*w*w
        sweep = rng.uniform(-.13,.13)*t*t + .246*w*(1-.36*t*t)
        p = root[i]+length[i]*(along[i]*t[...,None]+normal[i]*rise[...,None]+across[i]*sweep[...,None])
        add_patch(b,p,np.broadcast_to(normal[i],p.shape),skein(w,t,i%8),.45)
    if bat:
        from build_flying_mobs import BAT_RUMP
        # Two longer locks beneath the back coat. The belly of each curve,
        # not an invisible alpha tip, rests at the baked contact landmark.
        for i, contact in enumerate(BAT_RUMP):
            p = np.broadcast_to(contact, t.shape+(3,)).copy()
            p[...,0] += .019*w + np.sign(contact[0])*.008*(t-2/3)
            p[...,1] -= .093*(t-2/3)
            p[...,2] -= .092*(t-2/3)**2 + .006*w*w
            n = np.broadcast_to([0.,0.,1.],p.shape)
            add_patch(b,p,n,skein(w,t,i),.55)
        joints = np.vstack([joints, [[bones.index('pelvis'),0,0,0]]*len(BAT_RUMP)])
        weights = np.vstack([weights, [[1.,0.,0.,0.]]*len(BAT_RUMP)])
    return b.arrays(joints.repeat(t.size,0),weights.repeat(t.size,0)), {'locks':len(joints)}


def replace_groom(doc, binary, name, arrays, textures):
    """Append one terminal primitive. Rebuilds replace only this contiguous tail."""
    prims = doc['meshes'][0]['primitives']
    if doc['materials'][-1]['name'] == name:
        old = prims.pop()
        first = old['attributes']['POSITION']
        view = doc['accessors'][first]['bufferView']
        if old['indices'] != len(doc['accessors'])-1 or doc['images'][-1]['bufferView'] != len(doc['bufferViews'])-1:
            raise ValueError('Groom no longer last; rebuild from the base author')
        del binary[doc['bufferViews'][view]['byteOffset']:]
        del doc['accessors'][first:]
        del doc['bufferViews'][view:]
        del doc['textures'][-3:], doc['images'][-3:]
        doc['materials'].pop()
    blob = Blob()
    blob.data, blob.views, blob.accessors = binary, doc['bufferViews'], doc['accessors']
    attrs, indices = arrays
    if len(attrs['POSITION']) >= 65536 or not np.isfinite(attrs['POSITION']).all():
        raise ValueError('Invalid groom vertex range')
    attr = {key:blob.add(data, f'VEC{data.shape[1]}', bounds=key=='POSITION') for key,data in attrs.items()}
    prims.append(dict(attributes=attr,indices=blob.add(indices,'SCALAR',target=34963),material=len(doc['materials'])))
    slots = []
    for label,pixels in zip(('albedo','normal','orm'),textures):
        buf = io.BytesIO()
        Image.fromarray(np.clip(np.rint(pixels*255),0,255).astype(np.uint8)).save(buf,format='PNG')
        slots.append({'index':len(doc['textures'])})
        doc['textures'].append({'source':len(doc['images']),'sampler':0})
        doc['images'].append(dict(name=name+'_'+label,mimeType='image/png',bufferView=blob.add_view(buf.getvalue())))
    doc['materials'].append(dict(name=name,doubleSided=True,alphaMode='MASK',alphaCutoff=.44,
        normalTexture=slots[1],pbrMetallicRoughness=dict(baseColorTexture=slots[0],metallicFactor=0,
                                                       metallicRoughnessTexture=slots[2])))
    return slots


def grow(mob):
    folder,name,pigment,seed = RECIPES[mob]
    path = ROOT/folder/f'ironwood_{mob}.glb'
    doc,binary = read_glb(path)
    prims = doc['meshes'][0]['primitives']
    surface = prims[0]
    a = {k:accessor_data(doc,binary,v) for k,v in surface['attributes'].items()
         if k in ('POSITION','NORMAL','JOINTS_0','WEIGHTS_0')}
    tri = accessor_data(doc,binary,surface['indices']).reshape(-1,3)
    bones = [doc['nodes'][j]['name'] for j in doc['skins'][0]['joints']]
    rng = np.random.default_rng(seed)
    if mob == 'succubus':
        arrays, details, crown = mane(a, tri, bones, rng)
        binary = _replace_head_keratin(doc, binary, bones.index('Head'), crown)
    else:
        arrays,details = coat(a,tri,bones,rng,mob=='screech_bat')
    slots = replace_groom(doc,binary,name,arrays,maps(pigment,mob=='succubus',rng))
    meta = path.with_suffix('.json')
    data = json.loads(meta.read_text(encoding='utf-8'))
    data['mesh_triangles'] = sum(doc['accessors'][p['indices']]['count']//3 for p in prims)
    data['materials'] = [m['name'] for m in doc['materials']]
    data['embedded_images'] = len(doc['images'])
    data['groom'] = dict(source='Original skinned fibre ribbons and embedded pigment/normal/ORM; tools/mob_groom.py',
                         seed=seed,material=name,atlas_size=SIZE,triangles=len(arrays[1])//3,**details)
    if mob == 'succubus':
        pts = [doc['accessors'][p['attributes']['POSITION']] for p in prims]
        low = np.min([p['min'] for p in pts], axis=0)
        high = np.max([p['max'] for p in pts], axis=0)
        data.update(rest_bounds_min=low.round(6).tolist(), rest_bounds_max=high.round(6).tolist(),
                    height=round(float(high[1] - low[1]), 6))
    if mob=='screech_bat':
        data['mesh_vertices'] = sum(doc['accessors'][p['attributes']['POSITION']]['count'] for p in prims)
        data['surface_count'] = len(prims)
        data['material_maps'] = [m for m in data['material_maps'] if m['name']!=name]
        data['material_maps'].append(dict(name=name,atlas_size=SIZE,base_color=slots[0],normal=slots[1],
                                          metallic_roughness=slots[2],emission=None,double_sided=True))
        pts = [doc['accessors'][p['attributes']['POSITION']] for p in prims]
        data['rest_bounds_min'] = np.min([p['min'] for p in pts],axis=0).tolist()
        data['rest_bounds_max'] = np.max([p['max'] for p in pts],axis=0).tolist()
    write_glb(path,doc,binary)
    meta.write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    print(mob, data['mesh_triangles'], data['groom'])


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mob',choices=(*RECIPES,'all'),default='all',nargs='?')
    arg = parser.parse_args().mob
    for key in RECIPES if arg=='all' else [arg]:
        grow(key)
