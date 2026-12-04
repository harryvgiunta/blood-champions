#!/usr/bin/env python3
"""Forge the five field relics and their fracture pieces into a shared GLB.

    python tools/prepare_field_relics.py       (Python 3, NumPy, Pillow)

Everything is authored in final glTF coordinates (metres, Y-up, +Z front).
No Blender scene, source pack, visualisation device or network access needed.
"""
from hashlib import sha256
import json
from math import cos, sin, tau
from pathlib import Path
import struct

import numpy as np

from field_relic_paint import atlas, FIELDS, SIZE, TILE, GUTTER
from field_relic_fonts import life_font, wind_font
from field_relic_goods import guild_cache, powder_keg

OUT = Path(__file__).resolve().parents[1] / 'assets/props/field_relics'
FIELD_INDEX = {name: i for i, name in enumerate(FIELDS)}


def unit(v):
    return v / np.linalg.norm(v)


class Surface:
    """One indexed surface. UV seams, bevel normals and ink steps split vertices."""
    def __init__(self):
        self.vertices = []
        self.indices = []
        self._ids = {}

    def face(self, points, field, uv=None, tint=1.0):
        points = np.asarray(points, dtype=float)
        normal = np.zeros(3)
        for j in range(1, len(points)-1):
            normal += np.cross(points[j] - points[0], points[j+1] - points[0])
        if np.linalg.norm(normal) < 1.e-13:
            return
        normal = tuple(np.round(unit(normal), 7))
        if uv is None:
            # Project on the face's dominant plane, always run timber down the
            # screen in elevations. Keep both axes at the same texel density.
            ax = np.argmax(np.abs(normal))
            flat = points[:, ((2, 1), (0, 2), (0, 1))[ax]].copy()
            flat[:, 1] *= -1
            flat -= np.min(flat, axis=0)
            uv = .04 + .92*flat / max(.13, np.max(flat))
        field_id = FIELD_INDEX[field]
        tile = np.array([field_id%4, field_id//4])*TILE + GUTTER + .5
        uv = (tile + np.clip(uv, 0., 1.)*(TILE-2*GUTTER-1))/SIZE
        ids = []
        for p, tex in zip(points, uv):
            v = (*np.round(p, 7), *normal, *np.round(tex, 7), min(1., max(0., tint)))
            if v not in self._ids:
                self._ids[v] = len(self.vertices)
                self.vertices.append(v)
            ids.append(self._ids[v])
        for j in range(1, len(ids)-1):
            area = np.cross(points[j]-points[0], points[j+1]-points[0])
            if np.linalg.norm(area) > 1.e-12:
                self.indices.extend((ids[0], ids[j], ids[j+1]))

    def lathe(self, profile, field, n=32, center=(0, 0, 0), scale=(1, 1), phase=0):
        def ring_point(row, i):
            r, y = profile[row]
            a = phase + tau*(i%n)/n
            return (center[0]+r*sin(a)*scale[0], y+center[1], center[2]+r*cos(a)*scale[1])
        lengths = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(profile, axis=0), axis=1))))
        lengths /= max(lengths[-1], .001)
        for j in range(len(profile)-1):
            for i in range(n):
                p = [ring_point(row, s) for row, s in ((j,i),(j,i+1),(j+1,i+1),(j+1,i))]
                # Three panels around a turned piece; use arc length down mouldings.
                panels = 4 if n%4 == 0 else 1
                u = (i*panels % n)/n
                v, w = 1.-lengths[j], 1.-lengths[j+1]
                uv = [(u,v), (u+panels/n,v), (u+panels/n,w), (u,w)]
                if profile[j][0] == 0:
                    del p[1], uv[1]
                elif profile[j+1][0] == 0:
                    del p[-1], uv[-1]
                self.face(p, field, uv)

    def tube(self, points, radii, field, n=8):
        points = np.asarray(points, dtype=float)
        rings = []
        across = None
        for j, (p, r) in enumerate(zip(points, radii)):
            axis = unit(points[min(j+1,len(points)-1)]-points[max(j-1,0)])
            if across is None or abs(np.dot(across, axis)) > .99:
                across = np.eye(3)[np.argmin(abs(axis))]
            across = unit(across - np.dot(across, axis)*axis)
            side = np.cross(axis, across)
            rings.append([p+r*(across*cos(i*tau/n)+side*sin(i*tau/n)) for i in range(n)])
        self.face(rings[0][::-1], field)
        for j, (a, b) in enumerate(zip(rings, rings[1:])):
            for i in range(n):
                k = (i+1)%n
                self.face([a[i], a[k], b[k], b[i]], field,
                          [(i/n,j/(len(rings)-1)), ((i+1)/n,j/(len(rings)-1)),
                           ((i+1)/n,(j+1)/(len(rings)-1)), (i/n,(j+1)/(len(rings)-1))])
        self.face(rings[-1], field)

    def box(self, center, size, field, yaw=0):
        points = []
        for y in (-.5, .5):
            for x, z in ((-.5,.5), (.5,.5), (.5,-.5), (-.5,-.5)):
                x, z = x*size[0], z*size[2]
                points.append((center[0]+x*cos(yaw)+z*sin(yaw), center[1]+y*size[1],
                               center[2]+z*cos(yaw)-x*sin(yaw)))
        for ids in ((3,2,1,0), (4,5,6,7), (0,1,5,4), (1,2,6,5), (2,3,7,6), (3,0,4,7)):
            self.face([points[i] for i in ids], field)


def blade(m, outline, field, bevel_field, depth, yaw=0, dx=0, dz=0):
    """A hand-cut double-sided tablet with chamfered silhouette, in local XY."""
    # CCW viewed from +Z. Insets are homotheties (convex flake outlines).
    cx, cy = np.mean(outline, axis=0)
    def rim(s, z):
        result = []
        for x, y in outline:
            x, y = cx+(x-cx)*s, cy+(y-cy)*s
            result.append((dx+x*cos(yaw)+z*sin(yaw), y, dz+z*cos(yaw)-x*sin(yaw)))
        return result
    back, bk_edge, fr_edge, front = [rim(s, z*depth) for s,z in ((.87,-.5),(1.,-.31),(1.,.31),(.87,.5))]
    m.face(front, field)
    m.face(back[::-1], field)
    for a, b, mat in ((back,bk_edge,bevel_field),(bk_edge,fr_edge,field),(fr_edge,front,bevel_field)):
        for i in range(len(a)):
            k = (i+1)%len(a)
            m.face([a[i],a[k],b[k],b[i]], mat)


def breach_seal(m):
    # A socketed triskelion reliquary: three leaves of a single split stele,
    # each scored on its outer face. No walkable opening or door furniture.
    m.lathe([(0,0),(.57,0),(.70,.085),(.70,.16),(.61,.20),(.58,.29),(.49,.34),(0,.34)], 'basalt', 9)
    m.lathe([(.696,.105),(.713,.115),(.713,.135),(.696,.146)], 'silver', 9)
    for i, peak in enumerate((2.49,2.80,2.58)):
        a = i*tau/3
        def crown(x,y,z):
            return (x*cos(a)+z*sin(a),y,z*cos(a)-x*sin(a))
        # As the cut rises, its thick feet flare, peel away from the abyss,
        # then hook inwards to unequal chisel tips. Four bevels per section.
        sections = [(.21,.31,.18,.20),(.40,.43,.27,.21),(.81,.39,.23,.18),
                    (1.18,.43,.25,.19),(1.55,.47,.21,.18),
                    (1.92,.43,.20,.15),(peak-.28,.31,.15,.12),(peak,.18,.035,.045)]
        rings = []
        for j,(y, offset, w, d) in enumerate(sections):
            skew = .028*sin(j*1.35+i*.9)
            rings.append([crown(skew+x*w,y,offset+z*d) for x,z in
                          ((-.70,1),(.70,1),(1,.55),(1,-.55),(.70,-1),(-.70,-1),(-1,-.55),(-1,.55))])
        for j,(lo,hi) in enumerate(zip(rings,rings[1:])):
            for k in range(8):
                h = (k+1)%8
                m.face([lo[k],lo[h],hi[h],hi[k]], 'basalt' if k != 4 else 'void',
                       [(0,1),(1,1),(1,0),(0,0)], tint=.78 if k in (2,6) else 1.)
        m.face(rings[-1], 'violet')
        # Chased doubled-chevron ward gouges laid onto the real facets.
        for j in (2,3,4):
            lo, hi = np.array(rings[j][:2]), np.array(rings[j+1][:2])
            def glyph(u,v):
                l = (1-v)*lo+v*hi
                return l[0]*(1-u)+l[1]*u+np.array((sin(a),0,cos(a)))*.003
            for u,v in ((.08,.50),(.50,.92)):
                h0,h1 = (.71,.34) if u<.1 else (.34,.71)
                m.face([glyph(u,h0),glyph(v,h1),glyph(v,h1+.11),glyph(u,h0+.11)], 'violet')
        # Battered ward nails spanning each chain's two attachment lugs.
        for y in (.69, 1.69):
            m.tube([crown(0,y,.53),crown(0,y,.64),crown(0,y,.69)], [.076,.088,.049], 'brass', 8)
    for row,level in enumerate((.67,1.66)):
        for k in range(3):
            a, b = k*tau/3,(k+1)*tau/3
            p = np.array((.625*sin(a), level,.625*cos(a)))
            q = np.array((.625*sin(b), level,.625*cos(b)))
            # Each swaged chain link has an actual hole; neighbouring links
            # alternate planes. The middle droops under its own weight.
            direct = unit(q-p)
            outward = unit(np.cross(direct, [0,1,0]))
            for j in range(9):
                t = (j+.5)/9
                base = p*(1-t)+q*t + [0,-.13*sin(t*np.pi),0]
                secondary = unit(np.array((0,1,0)) + outward*(1.7 if j%2 else -.28))
                path = [base+direct*.089*cos(s*tau/8)+secondary*.044*sin(s*tau/8) for s in range(9)]
                m.tube(path, [.015]*len(path), 'silver' if j%3 else 'iron', 5)
    m.lathe([(0,.56),(.105,.84),(.22,1.20),(.25,1.46),(.16,1.91),(0,2.23)], 'void', 7)
    m.lathe([(0,.88),(.06,1.06),(.091,1.40),(.033,1.67),(0,1.86)], 'violet', 6,
            center=(0,0,.18), scale=(.60,.71))


def fragments():
    # Centres near zero: the Burst node rotates/scales each piece about itself.
    # Pieces share the full-size material library, not flat coloured particles.
    pieces = {}
    def piece(name):
        p = pieces[name] = Surface()
        return p
    m = piece('stave_chip')
    blade(m, [(-.09,-.33),(.047,-.39),(.096,-.10),(.081,.30),(.025,.24),(-.055,.37),(-.083,.12)], 'stave','soot',.053)
    m.box((0,-.12,.028),(.17,.053,.017),'iron')
    m = piece('cinder')
    m.lathe([(0,-.07),(.065,-.012),(.046,.098),(0,.18)],'ember',5)
    m = piece('smoke')
    m.lathe([(0,-.34),(.37,-.19),(.46,.04),(.36,.26),(.17,.38),(0,.40)],'soot',9,scale=(1,.85))
    m = piece('mint')
    m.lathe([(0,-.013),(.078,-.013),(.085,-.008),(.085,.008),(.077,.013),(0,.013)],'coin',16)
    for sign in (-1,1):
        rim = [(.069,.013*sign),(.066,.017*sign),(.058,.017*sign),(.052,.013*sign)]
        m.lathe(rim[::sign], 'brass', 16)
    m.lathe([(0,-.019),(.026,-.013),(.026,.013),(0,.019)],'brass',4)
    m=piece('plate')
    blade(m,[(-.18,-.095),(.13,-.124),(.19,.014),(.14,.10),(-.18,.09)],'leather','brass',.078)
    m.box((0,.042,.041),(.29,.022,.014),'brass')
    for mat, trim, suffix in [('rose','ivory','life'),('jade','silver','wind')]:
        m=piece(suffix+'_rim')
        blade(m,[(-.19,-.083),(.094,-.12),(.18,.071),(.12,.12),(-.15,.094)],mat,trim,.10)
        m=piece(suffix+'_drop')
        m.lathe([(0,-.088),(.044,-.035),(.051,0),(.031,.06),(0,.14)],'ichor' if suffix=='life' else 'spring',8)
    m=piece('leaf')
    blade(m,[(-.052,-.033),(0,-.19),(.067,-.034),(.081,.061),(.019,.15),(-.035,.070)],'ichor','rose',.028)
    m=piece('gust')
    # Bent, tapering blade of foam, no translucent crossed cards.
    for j in range(10):
        def tip(k, side):
            t=k/10
            a=t*2.75
            return (sin(a)*.45, t*.27+side*(.006+.032*sin(t*np.pi)), cos(a)*.45)
        p=[tip(j,-1),tip(j+1,-1),tip(j+1,1),tip(j,1)]
        m.face(p,'spring'); m.face(p[::-1],'spring')
    m=piece('shale')
    blade(m,[(-.10,-.29),(.094,-.20),(.12,.082),(.035,.31),(-.078,.20),(-.127,.031)],'basalt','violet',.14)
    m=piece('rift')
    # Disc in XY: its emissive rim knots around an opaque, almost black lens.
    layers=[(0,.036,'void'),(.74,.032,'void'),(.83,.074,'void'),(.89,.087,'violet'),(1.,0,'basalt')]
    for j in range(1,len(layers)):
        r,z,_=layers[j-1]; s,h,field=layers[j]
        for k in range(48):
            def point(k,rad,d):
                a=k*tau/48
                return (cos(a)*rad*(1+.022*cos(3*a)),sin(a)*rad,d)
            points=[point(k,r,z),point(k,s,h),point(k+1,s,h),point(k+1,r,z)]
            if r == 0: points.pop()
            m.face(points,field); m.face([(x,y,-z) for x,y,z in points[::-1]],field)
    return pieces


class GLB:
    def __init__(self):
        self.bin = bytearray()
        self.doc = {'asset':{'version':'2.0','generator':'Ironwood field relic forge 1'},
                    'scene':0,'scenes':[{'name':'FieldRelics','nodes':[]}], 'nodes':[],
                    'meshes':[], 'materials':[], 'bufferViews':[], 'accessors':[]}

    def view(self, data, target=None):
        self.bin.extend(b'\x00'*(-len(self.bin)%4))
        views = self.doc['bufferViews']
        v = {'buffer':0,'byteOffset':len(self.bin),'byteLength':len(data)}
        if target: v['target'] = target
        views.append(v)
        self.bin.extend(data)
        return len(views)-1

    def accessor(self, data, dtype, typ, component, target=34962, bounds=False):
        a = np.ascontiguousarray(data, dtype=dtype)
        item = {'bufferView':self.view(a.tobytes(), target),'componentType':component,
                'count':len(a),'type':typ}
        if bounds:
            item.update(min=a.min(axis=0).tolist(), max=a.max(axis=0).tolist())
        table=self.doc['accessors']; table.append(item)
        return len(table)-1

    def add(self, name, surface, offset):
        v = np.array(surface.vertices)
        a = self.accessor
        positions = v[:,:3].astype('<f4')
        attrs = {'POSITION':a(positions,'<f4','VEC3',5126,bounds=True),
                 'NORMAL':a(v[:,3:6],'<f4','VEC3',5126),'TEXCOORD_0':a(v[:,6:8],'<f4','VEC2',5126),
                 'COLOR_0':a(np.repeat(v[:,8,None],3,axis=1),'<f4','VEC3',5126)}
        wide = len(v)>65535
        idx = a(surface.indices,'<u4' if wide else '<u2','SCALAR',5125 if wide else 5123,34963)
        mesh = len(self.doc['meshes'])
        self.doc['meshes'].append({'name':name,'primitives':[{'attributes':attrs,'indices':idx,'material':0}]})
        self.doc['scenes'][0]['nodes'].append(len(self.doc['nodes']))
        self.doc['nodes'].append({'name':name,'mesh':mesh,'translation':offset})
        return {'vertices':len(v),'triangles':len(surface.indices)//3,'opaque_surfaces':1,
                'bounds_min_m':positions.min(axis=0).round(6).tolist(),
                'bounds_max_m':positions.max(axis=0).round(6).tolist()}

    def finish(self, maps):
        self.doc['images'] = [{'name':'Relic_'+s,'mimeType':'image/png','bufferView':self.view(blob)}
            for s,blob in zip(('Pigment','ORM','Tooling'),maps)]
        self.doc['samplers'] = [{'magFilter':9729,'minFilter':9987,'wrapS':33071,'wrapT':33071}]
        self.doc['textures'] = [{'source':i,'sampler':0} for i in range(3)]
        self.doc['materials'] = [{'name':'EngravedRelics','alphaMode':'OPAQUE',
            'pbrMetallicRoughness':{'baseColorTexture':{'index':0},'metallicRoughnessTexture':{'index':1}},
            'occlusionTexture':{'index':1},'normalTexture':{'index':2,'scale':.72}}]
        self.doc['buffers']=[{'byteLength':len(self.bin)}]
        js=json.dumps(self.doc,separators=(',',':')).encode(); js+=b' '*(-len(js)%4)
        self.bin.extend(b'\x00'*(-len(self.bin)%4))
        return (struct.pack('<4sII',b'glTF',2,28+len(js)+len(self.bin)) +
                struct.pack('<I4s',len(js),b'JSON')+js + struct.pack('<I4s',len(self.bin),b'BIN\0')+self.bin)


def main():
    glb=GLB()
    manifest={'units':'metres','up':'+Y','front':'+Z','pivot':'ground centre',
              'source':'Original; tools/prepare_field_relics.py and field_relic_* modules',
              'license':'CC BY-NC-SA 4.0','atlas_pixels':[SIZE,SIZE], 'tile_fields':list(FIELDS),
              'maps':['sRGB pigment','linear ORM: R occlusion=1, G roughness, B metallic',
                      'OpenGL tangent-space normal'], 'props':{},'debris':{}}
    for i,sculpt in enumerate((powder_keg,life_font,wind_font,guild_cache,breach_seal)):
        obj=Surface(); sculpt(obj)
        name=sculpt.__name__
        manifest['props'][name]=glb.add(name,obj,[i*2.15,0,0])
        bounds=manifest['props'][name]
        if abs(bounds['bounds_min_m'][1])>.003 or not (1.0 <= bounds['bounds_max_m'][1] <= (3 if name=='breach_seal' else 1.6)):
            raise ValueError(f'{name}: not foot-centred or outside visual height budget: {bounds}')
        if len(obj.indices)//3 > 16000:
            raise ValueError(f'{name}: excessive geometry')
    for i,(name,obj) in enumerate(fragments().items()):
        manifest['debris'][name]=glb.add('fx_'+name,obj,[i*.8,.5,-3.])
    maps=atlas(); blob=glb.finish(maps)
    manifest['sha256']=sha256(blob).hexdigest()
    manifest['embedded_png_sha256']=[sha256(data).hexdigest() for data in maps]
    OUT.mkdir(parents=True,exist_ok=True)
    (OUT/'field_relics.glb').write_bytes(blob)
    (OUT/'field_relics.json').write_text(json.dumps(manifest, indent=2)+'\n',encoding='utf-8')
    print('Field relic library:',manifest['sha256'])
    for name,row in manifest['props'].items(): print(name, row)


if __name__=='__main__':
    main()
