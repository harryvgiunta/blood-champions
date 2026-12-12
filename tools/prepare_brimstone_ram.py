"""Brimstone ram. Blender 5.1: blender -b --python-exit-code 1 -P tools/prepare_brimstone_ram.py

All forms are drawn here in metres, X across, +Y towards the nose, Z up.
Uses the wolf's joint hierarchy and pose tools, and the forest atlas rasterizer.
No source assets or downloads. Runtime assets: CC BY-NC-SA 4.0 (LICENSE.md §3).
"""
from __future__ import annotations

import hashlib
import json
import struct
import sys
from math import acos, atan2, cos, pi, sin, tau
from pathlib import Path
from types import SimpleNamespace

import bpy
import numpy as np
from mathutils import Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import forest_surface as field
import prepare_forest_mobs as forest
import prepare_wolf as wolf

MOB = 'brimstone_ram'
NAME = 'BrimstoneRam'
ROOT = TOOLS.parent
OUT = ROOT / 'assets/characters/sanctuary/ironwood_brimstone_ram.glb'
WORK = ROOT / '.runtime/brimstone_ram'
SIDES = [('l', 1), ('r', -1)]
SEED = 67193
FPS = wolf.FPS
DURATIONS = dict(idle=2.6, walk=.6, run=.4, attack=1.8, hit=.5, death=1.1)
GAITS = {
    'walk': dict(stride=1.8, duty=.42, contact_offsets=dict(hind_l=0, hind_r=.5, fore_l=.5, fore_r=0)),
    'run': dict(stride=5.6, duty=.17, contact_offsets=dict(hind_l=0, hind_r=.125, fore_l=.46, fore_r=.585)),
}


def skeleton():
    joints = wolf.JOINTS
    spine = [(0,-.60,1.01), (0,-.30,1.02), (0,.01,1.05), (0,.32,1.10),
             (0,.56,1.15), (0,.79,1.30), (0,1.105,1.385), (0,1.47,1.15)]
    for i, name in enumerate(('pelvis','spine_01','spine_02','chest','neck_01','neck_02','head')):
        joints[name] = spine[i], spine[i+1]
    joints['jaw'] = (0,1.10,1.22), (0,1.48,.995)
    tail = [(0,-.887,1.11),(0,-.984,1.08),(0,-1.043,.985),(0,-1.06,.885),(0,-1.074,.795)]
    for i in range(4):
        joints[f'tail_0{i+1}'] = tail[i],tail[i+1]
    for side, s in SIDES:
        joints['ear_'+side] = (.20*s,1.017,1.38), (.494*s,.985,1.34)
        joints['scapula_'+side] = (.258*s,.28,1.212), (.258*s,.502,.978)
        for group, x, path in [
            ('fore',.258,[(.502,.978),(.249,.664),(.434,.374),(.423,.165),(.456,.101),(.56,.04)]),
            ('hind',.218,[(-.60,1.01),(-.355,.687),(-.682,.423),(-.584,.169),(-.55,.101),(-.45,.04)])
        ]:
            chain = group+'_'+side
            points = [(s*x,y,z) for y,z in path]
            for i, bone in enumerate(wolf.LEG_CHAINS[chain]):
                joints[bone] = points[i],points[i+1]
            wolf.PAW_REST[chain] = Vector(points[3])
    rig = wolf.build_armature()
    rig.name = rig.data.name = NAME + 'Armature'
    return rig


class Skin:
    """Indexed control cage. Weights live on the cage and subdivide with it."""
    def __init__(self):
        self.v, self.f, self.weights = [], [], []

    def ring(self, points, weight):
        start = len(self.v)
        for p in points:
            self.v.append(p)
            self.weights.append(weight if isinstance(weight, dict) else {weight:1})
        return list(range(start,len(self.v)))

    def join(self, a, b, omit=()):
        for i in range(len(a)):
            if i not in omit:
                j = (i+1)%len(a)
                self.f.append((a[i],a[j],b[j],b[i]))

    def loft(self, rows):
        last = None
        for points, weight in rows:
            row = self.ring(points,weight)
            if last is None:
                self.f.append(row)
            else:
                self.join(last,row)
            last = row
        self.f.append(last)

    def object(self, mat, subdiv=False):
        obj = forest.link_mesh(mat.name, self.v,self.f,mat)
        groups = {}
        for i, weights in enumerate(self.weights):
            for name, value in weights.items():
                if name not in groups:
                    groups[name] = obj.vertex_groups.new(name=name)
                groups[name].add([i],value,'REPLACE')
        forest.set_active(obj)
        if subdiv:
            sub = obj.modifiers.new('Round control cage','SUBSURF')
            sub.levels = 1
            bpy.ops.object.modifier_apply(modifier=sub.name)
            # Relax the inset rings into the armpits; the inner elbow sweeps
            # through a much larger arc than the barrel when gathering.
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.select_mode(type='VERT')
            bpy.ops.mesh.select_all(action='DESELECT')
            bpy.ops.object.mode_set(mode='OBJECT')
            for v in obj.data.vertices:
                v.select = .39<v.co.z<1.16 and -.91<v.co.y<.73
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.object.vertex_group_smooth(group_select_mode='ALL',factor=.72,repeat=8)
            bpy.ops.object.mode_set(mode='OBJECT')
            bpy.ops.object.vertex_group_limit_total(limit=4)
            bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        return obj


def blend(a,b,t):
    return {a:1-t,b:t}


def oval(c, u, v, n=12, exponent=1):
    def power(x):
        return abs(x)**exponent * (-1 if x<0 else 1)
    return [Vector(c) + power(cos(t*tau/n))*Vector(u) + power(sin(t*tau/n))*Vector(v) for t in range(n)]


def sweep(skin, path, weight, across=(1,0,0), depth=1, n=10):
    centers = [Vector(p[:3]) for p in path]
    rows = []
    for i, (c, p) in enumerate(zip(centers,path)):
        tangent = (centers[min(i+1,len(path)-1)]-centers[max(i-1,0)]).normalized()
        b = tangent.cross(Vector(across)).normalized()
        a = b.cross(tangent)
        rows.append((oval(c,p[3]*a,p[3]*depth*b,n),weight))
    skin.loft(rows)


def body(skin):
    # Dorsal and ventral guides diverge around the heavy brisket and throat,
    # then converge down the convex nasal bridge. Width is half-beam.
    hip, loin, rib, chest, neck, poll, head = ('pelvis','spine_01','spine_02','chest','neck_01','neck_02','head')
    profile = [
        (-.98,1.06,-.98,.91,.107,hip),
        (-.934,1.17,-.936,.722,.219,hip),
        (-.855,1.223,-.852,.65,.310,hip),
        (-.754,1.254,-.75,.613,.35,hip),
        (-.62,1.25,-.612,.60,.364,hip),
        (-.487,1.233,-.49,.613,.338,blend(hip,loin,.25)),
        (-.354,1.21,-.347,.627,.293,blend(hip,loin,.65)),
        (-.21,1.224,-.214,.585,.310,loin),
        (-.04,1.258,-.04,.522,.35,blend(loin,rib,.53)),
        (.131,1.297,.13,.47,.393,rib),
        (.251,1.326,.247,.439,.435,blend(rib,chest,.55)),
        (.377,1.347,.382,.42,.467,chest),
        (.522,1.373,.509,.441,.468,chest),
        (.64,1.421,.637,.533,.406,blend(chest,neck,.24)),
        (.727,1.474,.735,.658,.345,blend(chest,neck,.6)),
        (.80,1.538,.83,.818,.324,neck),
        (.86,1.593,.89,.988,.29,blend(neck,poll,.72)),
        (.951,1.658,.998,1.09,.269,blend(poll,head,.62)),
        (1.074,1.70,1.125,1.105,.267,head),
        (1.193,1.665,1.20,1.078,.253,head),
        (1.29,1.611,1.276,1.059,.224,head),
        (1.378,1.515,1.323,1.039,.182,head),
        (1.453,1.409,1.38,1.018,.147,head),
        (1.526,1.294,1.433,1.005,.14,head),
        (1.571,1.188,1.507,.99,.154,head),
        (1.593,1.126,1.55,1.017,.13,head),
        (1.598,1.088,1.58,1.049,.088,head),
    ]
    rings = []
    sockets = [(2,'hind'),(9,'fore')]
    for i, (yt,zt,yb,zb,w,weight) in enumerate(profile):
        ring = []
        for j in range(20):
            a = tau*j/20
            k = min(j,20-j)
            f = (1+cos(a))*.5
            x,y,z = w*sin(a), yb+(yt-yb)*f, zb+(zt-zb)*f
            wt = weight
            for start, group in sockets:
                if start<=i<=start+4 and 3<=k<=9:
                    side = 'l' if j<10 else 'r'
                    limb = wolf.LEG_CHAINS[group+'_'+side][0]
                    interior = start<i<start+4
                    if interior and 4<k<9:
                        break  # removed patch: leg edge loops continue from this rim
                    if k==4 and interior:
                        x *= 1.04
                        z += .022
                        wt = blend(limb,'scapula_'+side if group=='fore' else hip,.55)
                    elif k in (5,6,7,8):
                        wt = blend(chest if group=='fore' else hip,limb,.36)
            else:
                if 18<=i<=21 and k in (6,7):
                    x *= 1.085
                if 21<=i<=24 and k<4:
                    x *= .91
                ring.extend(skin.ring([(x,y,z)],wt))
                continue
            ring.append(None)
        if rings:
            cut = any(start<i<=start+4 for start,_ in sockets)
            skin.join(rings[-1],ring,(*range(4,9),*range(11,16)) if cut else ())
        else:
            skin.f.append(ring)
        rings.append(ring)
    skin.f.append(rings[-1])
    for start, group in sockets:
        for side,s in SIDES:
            rim = ([rings[i][4*s] for i in range(start,start+4)] +
                   [rings[start+4][j*s] for j in range(4,9)] +
                   [rings[i][9*s] for i in range(start+4,start,-1)] +
                   [rings[start][j*s] for j in range(9,4,-1)])
            leg(skin,rim,group,side,s)
    skin.loft([(oval((0,y,z),(r,0,0),(0,r*.93,-r*.55)), 'tail_0'+str(index))
               for index,y,z,r in [(1,-.872,1.121,.060),(1,-.972,1.09,.086),(2,-1.033,1.01,.090),
                                   (3,-1.07,.911,.071),(4,-1.085,.844,.047),(4,-1.08,.77,.009)]])


def leg(skin, rim, group, side, s):
    # First sections slant from the high outside deltoid into the armpit.
    upper,lower,cannon,foot,_ = wolf.LEG_CHAINS[group+'_'+side]
    elbow = blend(upper,lower,.48)
    joint = blend(lower,cannon,.55)
    ankle = blend(cannon,foot,.58)
    if group=='fore':
        rows = [(.279,.379,.793,.184,.24,.258,blend('scapula_'+side,upper,.69)),
                (.281,.351,.675,.16,.20,.158,upper),(.274,.327,.587,.12,.16,.083,elbow),
                (.265,.338,.528,.094,.119,.041,lower),(.258,.38,.46,.069,.093,0,lower),
                (.258,.431,.397,.069,.073,0,blend(lower,cannon,.22)),
                (.258,.44,.363,.073,.079,0,joint),(.258,.434,.326,.065,.063,0,cannon),
                (.258,.421,.258,.048,.054,0,cannon),(.258,.417,.194,.061,.061,0,cannon),
                (.258,.43,.158,.067,.067,0,ankle),(.258,.448,.119,.069,.068,0,foot),
                (.258,.462,.079,.062,.053,0,foot)]
    else:
        rows = [(.231,-.59,.825,.167,.256,.20,blend('pelvis',upper,.60)),
                (.236,-.541,.739,.151,.237,.139,upper),(.229,-.513,.666,.137,.201,.061,blend(upper,lower,.25)),
                (.218,-.49,.60,.116,.143,.015,elbow),(.218,-.545,.554,.093,.124,0,lower),
                (.218,-.643,.484,.063,.092,0,lower),(.218,-.69,.432,.072,.091,0,joint),
                (.218,-.668,.39,.061,.064,0,cannon),(.218,-.627,.292,.047,.054,0,cannon),
                (.218,-.594,.201,.054,.057,0,cannon),(.218,-.585,.159,.067,.062,0,ankle),
                (.218,-.561,.118,.067,.064,0,foot),(.218,-.553,.081,.057,.057,0,foot)]
    for x,y,z,w,d,dz,weight in rows:
        points = []
        for j in range(len(rim)):
            a = tau*(j-2)/len(rim)
            points.append((s*(x+w*cos(a)),y+d*sin(a),z+dz*cos(a)))
        row = skin.ring(points,weight)
        skin.join(rim,row)
        rim = row
    skin.f.append(rim)


def feet(horn):
    for chain, rest in wolf.PAW_REST.items():
        foot, toe = wolf.LEG_CHAINS[chain][-2:]
        for s in (-1,1):
            # Taper into a hard flat sole with the inner wall almost vertical.
            rows = []
            for z,y,w,d,gap in [(.005,.058,.042,.115,.005),(.016,.061,.044,.118,.004),
                                (.074,.037,.042,.093,.003),(.112,.02,.040,.077,.002),
                                (.135,.009,.031,.061,.001),(.14,0,.023,.046,.001)]:
                pts = oval((rest.x+s*(gap+w),rest.y+y,z),(w,0,0),(0,d,0),12,.68)
                for p in pts:
                    p.x += s*.095*(p.y-rest.y)
                rows.append((pts, toe if z<.10 else foot))
            horn.loft(rows)
            sweep(horn,[(rest.x+.032*s,rest.y-.032,.172,.019),
                        (rest.x+.037*s,rest.y-.066,.151,.021),
                        (rest.x+.043*s,rest.y-.091,.109,.004)],foot,n=7)


def horn_curl(horn, s):
    # Helix opens outboard as it turns under the cheek. Crown, heel, hook.
    guides = [(.139,1.137,1.523,.158),(.254,1.154,1.668,.183),(.368,1.054,1.775,.174),
              (.432,.851,1.779,.158),(.475,.692,1.636,.145),(.498,.659,1.439,.129),
              (.51,.744,1.251,.115),(.525,.923,1.126,.106),(.557,1.144,1.132,.093),
              (.589,1.304,1.278,.079),(.628,1.341,1.48,.059),(.68,1.263,1.65,.038),
              (.758,1.091,1.81,.003)]
    control = [Vector((s*x,y,z,r)) for x,y,z,r in guides]
    def point(t):
        i = min(int(t),len(control)-2)
        u = t-i
        a,b,c,d = [control[min(max(0,k),len(control)-1)] for k in range(i-1,i+3)]
        return b+.5*u*(c-a+u*(2*a-5*b+4*c-d+u*(3*(b-c)+d-a)))
    rows = []
    for i in range(145):
        t = i/12
        p = point(t)
        tangent = (point(t+.001)-point(t-.001)).xyz.normalized()
        b = tangent.cross(Vector((s,0,0))).normalized()
        a = b.cross(tangent)
        pts = []
        for j in range(18):
            theta = tau*j/18+.13*t
            # Scalene rounded triangular keratin section, asymmetric annuli.
            phase = tau*(t*2.46+.08*sin(theta*2+t)+.047*sin(3*t))
            ridge = .064*cos(phase) + .026*sin(2*phase)
            radius = p.w*(1+.10*cos(3*theta+.39*t)+ridge+.019*sin(8*theta))
            pts.append(p.xyz+radius*(a*.94*cos(theta)+b*sin(theta)))
        rows.append((pts,'head'))
    horn.loft(rows)


def face(hide, dark, fire, s, side):
    ear = 'ear_'+side
    hide.loft([(oval((s*x,y,z),(0,d,.35*d),(0,0,h),10), ear)
               for x,y,z,d,h in [(.178,1.022,1.386,.042,.063),(.266,1.002,1.389,.063,.077),
                                 (.381,.981,1.383,.054,.076),(.469,.956,1.368,.031,.052),
                                 (.533,.94,1.352,.004,.007)]])
    sweep(dark,[(.24*s,1.045,1.39,.016),(.36*s,1.025,1.386,.042),(.49*s,.976,1.375,.005)],ear,(0,0,1),.45)
    # Canted almond orbit. The slit is horizontal like a sheep's pupil.
    along = Vector((.60*s,-.8,.26)).normalized()
    normal = Vector((.8*s,.60,0))
    up = Vector((-.16*s,.206,.964))
    eye = Vector((.192*s,1.32,1.379))
    def lens(material, offset, length, height, thickness):
        material.loft([(oval(eye+normal*(offset+thickness*sin(a)),along*(length*cos(a)),up*(height*cos(a)),14),'head')
                       for a in (-1.42,-.76,0,.69,1.25,1.52)])
    lens(dark,0,.091,.052,.035)
    lens(fire,.019,.067,.029,.027)
    lens(dark,.045,.041,.005,.003)
    sweep(hide,[(.078*s,1.399,1.431,.018),(.157*s,1.37,1.438,.047),(.244*s,1.281,1.49,.057),
                (.266*s,1.18,1.517,.008)],'head',(0,0,1),.86)
    sweep(hide,[(.118*s,1.379,1.326,.011),(.218*s,1.302,1.328,.033),
                (.261*s,1.209,1.352,.039),(.245*s,1.127,1.39,.013)],'head',(0,0,1),.88)
    sweep(dark,[(.028*s,1.59,1.08,.01),(.069*s,1.578,1.115,.023),(.101*s,1.551,1.129,.016),
                (.124*s,1.533,1.101,.005)],'head',(0,0,1),.8)
    sweep(dark,[(0,1.569,1.021,.008),(.078*s,1.541,1.009,.012),(.133*s,1.482,1.018,.012),
                (.136*s,1.393,1.052,.01),(.131*s,1.334,1.082,.002)],'head')
    if s==1:
        hide.loft([(oval((0,y,z),(w,0,0),(0,0,d)), 'jaw') for y,z,w,d in
                   [(1.122,1.163,.108,.067),(1.264,1.102,.152,.082),(1.363,1.03,.132,.079),
                    (1.451,.99,.124,.057),(1.517,.993,.107,.041),(1.551,.993,.052,.022)]])
        sweep(dark,[(0,1.601,1.083,.004),(0,1.592,1.049,.006),(0,1.559,1.008,.005)],'head')


def locks(hide):
    # Broken wool edge on the ridge, chest bib, chin and haunch, not a canine tail.
    for s in (-1,1):
        for i in range(6):
            y = .84-.105*i
            z = 1.516-.054*i+.002*i*i
            x = s*(.065+.013*i)
            bone = 'neck_01' if i<3 else 'chest'
            sweep(hide,[(x,y,z-.075,.078),(x,y-.047,z+.037,.085),
                        (x*1.21,y-.142,z+.076,.039),(x*1.23,y-.226,z+.081,.002)],bone,depth=.76,n=8)
        for i in range(4):
            y,z = .856-.064*i, .91-.124*i
            x = s*(.093+.024*(i%2))
            sweep(hide,[(x,y-.099,z+.069,.097),(x,y-.003,z,.109),(x*1.14,y-.009,z-.094,.07),
                        (x*1.14,y-.051,z-.202,.004)],'neck_01' if i==0 else 'chest',n=9)
        for i in range(3):
            x = s*(.028+.032*i)
            sweep(hide,[(x,1.394,.997,.041),(x,1.389,.946,.047),
                        (x*1.08,1.354,.837+.032*i,.003)],'jaw',n=7)
        for i in range(4):
            y = .71-.064*i
            z = 1.231-.122*i
            x = s*(.316+.038*i)
            sweep(hide,[(x*.79,y,z+.086,.084),(x,y-.04,z,.085),(x*1.15,y-.14,z-.086,.046),
                        (x*1.12,y-.256,z-.162,.003)],'scapula_l' if s>0 else 'scapula_r',(0,0,1),.76,n=8)


def geometry():
    hide, horn, dark, fire = (Skin() for _ in range(4))
    body(hide)
    shoulder = max(z for x,y,z in hide.v if .24<y<.48 and abs(x)<.15)
    locks(hide)
    feet(horn)
    for side,s in SIDES:
        horn_curl(horn,s)
        face(hide,dark,fire,s,side)
    pupil = wolf.make_material(NAME+'_Jet',(.006,.002,.002),.42)
    eye = wolf.make_material(NAME+'_Ember',(1,.52,.031),.21)
    shader = eye.node_tree.nodes['Principled BSDF']
    shader.inputs['Emission Color'].default_value = (1,.36,.022,1)
    shader.inputs['Emission Strength'].default_value = 7
    mesh = forest.join_parts(hide.object(forest.material('hide'),True),
                             [horn.object(forest.material('horn')),dark.object(pupil),fire.object(eye)],NAME+'Mesh')
    tri = mesh.modifiers.new('Bake triangles','TRIANGULATE')
    bpy.ops.object.modifier_apply(modifier=tri.name)
    return mesh,shoulder


# Rest-space pigment and relief. In particular, no dependency on the shape of
# the uv islands: the shoulder flows into the bib even across its seams.
def faults(p):
    """Distance between nearest two jittered basalt cells, in cell units."""
    base = np.floor(p).astype(np.int32)
    a = b = np.full(len(p),10.,np.float32)
    lut = np.random.default_rng(SEED).uniform(.15,.85,(8192,3)).astype(np.float32)
    for offset in np.ndindex(3,3,3):
        cell = base + np.array(offset,np.int32)-1
        i = (cell[:,0]*137 ^ cell[:,1]*593 ^ cell[:,2]*1423) & 8191
        delta = p - cell.astype(np.float32) - lut[i]
        d = np.einsum('ij,ij->i', delta, delta)
        b = np.minimum(b,np.maximum(a,d))
        a = np.minimum(a,d)
    return np.sqrt(b)-np.sqrt(a)


def pigment(surface, p, palette, seed, grade):
    x,y,z = p.T
    x = np.abs(x)
    smooth = field._smoothstep
    tab = field._table(seed)
    def noise(freq, salt, coords=p):
        return field._value3(coords,(freq,)*3 if isinstance(freq,int) else freq,salt,tab)
    broad = noise(5,1)
    grit = noise(126,2)
    grain = noise(38,3)
    flake = .48*broad+.34*grain+.18*grit
    def tint(start,end,t):
        return np.array(start,np.float32)+(np.array(end,np.float32)-start)*t[:,None]
    if surface=='hide':
        # Cinder grey hackles, russet flanks, dark belly, a pale forehead blaze
        # surrounded by the deep black mask of a bighorn.
        mask = smooth(1.08,1.30,y)
        mane = smooth(.04,.68,y)*smooth(1.22,.96,y)*smooth(.87,1.4,z)
        ash = smooth(.87,1.23,z+.27*(broad-.5))
        blaze = smooth(.103,.015,x+.044*(grain-.5))*mask*smooth(1.04,1.5,z)
        stockings = smooth(.29,.56,z)
        grain_coords = p.copy()
        grain_coords[:,1] -= z*.53*stockings + .047*broad + .013*grain
        grain_coords[:,0] += .026*broad
        curls = noise((51,41,7),7,grain_coords)
        strands = noise((155,122,15),8,grain_coords)
        lamb = curls*.63+strands*.37
        colour = tint([.089,.065,.084],[.326,.229,.198],flake)
        colour += (ash*.072+blaze*.28+(.22*lamb-.11))[:,None]
        colour *= (.53+.47*stockings-.25*mane-.27*mask)[:,None]
        q = p * np.array([5.8,4.6,4.1],np.float32)
        q[:,1] -= 2.24*z
        q[:,2] += (broad-.5)*.49+(grain-.5)*.12
        q[:,0] += (noise(14,9)-.5)*.27
        distance = faults(q)
        heat = smooth(.27,.72,broad+.15*(grain-.5))
        heat *= (1-.94*mask)*smooth(.12,.48,z)
        heat = np.maximum(heat, .83*mane)
        width = .068*heat+.013
        lava = smooth(.025,-.009,distance-width)*heat
        halo = smooth(.34,0,distance)*heat
        # Forked rune running into the keystone of the brow.
        rune = np.abs(x - np.abs(z-1.553)*.63 + .008*(grain-.5))
        lava = np.maximum(lava,smooth(.021,.006,rune)*mask*smooth(1.36,1.47,z))
        height = .33+.29*lamb+.21*flake-.245*smooth(.123,0,distance)
        rough = .82+.22*(grit-.5)-.19*halo
    else:
        hoof = smooth(.32,.20,z)
        # Growth fissures proceed around the curl axis. Dusk-red bases give
        # way to fluted ash keratin and an incandescent worn cutting edge.
        angle = np.arctan2(y-1.006,z-1.447)
        beds = angle*56 + 3.5*x + 2*broad+.43*grain
        vane = .5+.5*np.cos(beds)
        growth = .5+.5*np.cos(2.35*beds)
        band = .43*vane+.22*growth+.35*flake
        tips = smooth(.60,.737,x+.032*(flake-.5))*smooth(1.35,1.75,z)
        colour = tint([.135,.086,.103],[.558,.402,.283],band)
        colour += (tips*.277+.16*(grit-.5))[:,None]
        colour *= (1-.49*hoof)[:,None]
        # Break up the rings, leaving only irregular glowing fragments.
        crack = np.abs(np.sin(beds*.237+.59*grain))
        halo = smooth(.57,.018,crack)*smooth(.31,.79,broad)*(1-hoof)
        lava = smooth(.145,.02,crack)*smooth(.26,.68,broad)*(1-hoof)
        lava += .8*hoof*smooth(.011,.003,abs(z-.098+.01*grain))
        lava = np.maximum(lava, tips**3*.91)
        rough = .4+.31*flake-.13*growth
        height = .26+.37*band+.135*grit-.19*halo
    colour += halo[:,None]*np.array([.56,.072,.006])
    colour += lava[:,None]*np.array([1,.24,.014])
    emit = np.stack((lava+.12*halo, .34*lava**1.79+.01*halo, .029*lava**3),axis=1)
    return dict(albedo=colour,roughness=rough,height=height,emission=emit)


def normals(height,strength):
    # Blender pixels are bottom row first, unlike a top-down raster.
    return field.normal_map(height[::-1],strength)[::-1]


def texture(mesh):
    forest.styles = SimpleNamespace(
        material_name=lambda surface: NAME+'_'+surface.title(), palette=lambda *_: None,
        SURFACES={'hide':dict(size=1024,rough=(.51,.92),normal=2.8),
                  'horn':dict(size=1024,rough=(.28,.76),normal=2.3)})
    forest.surfaces = SimpleNamespace(sample=pigment,normal_map=normals)
    forest.SEED = SEED
    for i,key in enumerate(('hide','horn')):
        mesh.data.materials[i].name = forest.styles.material_name(key)
    forest.unwrap_per_material(mesh)
    for i,key in enumerate(('hide','horn')):
        material = forest.bake_material(mesh,i,key,MOB,WORK)
        material.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value = 3.3
        mesh.data.materials[i] = material


def motion(key,t):
    """Sagittal poses. Neck and head angles below are absolute in the strike plane."""
    p = (t / DURATIONS[key]) % 1
    beat = tau*p
    def curve(*points):
        return wolf.keyed(t,points)
    y = z = pitch = neck = head = tail = yaw = jaw = roll = twist = 0
    ear = sin(beat)
    if key=='idle':
        z = .009*sin(beat)
        pitch = .011*sin(beat)
        neck = .029*sin(beat-.24)
        head = .042*sin(beat+.3)-.014*sin(2*beat)
        yaw = curve((0,0),(.61,.13),(1.12,.12),(1.8,-.11),(2.6,0))
        ear += 2*curve((.95,0),(1.06,1),(1.22,0))
        tail = .27*sin(2*beat)
        jaw = .02*(1-cos(3*beat))
    elif key=='walk':
        z = -.018+.035*cos(2*beat+.48)
        pitch = -.017*cos(2*beat-.4)
        neck = -.115-.042*cos(2*beat)
        head = -.14-.043*sin(2*beat)
        tail = .36*sin(beat-.45)
    elif key=='run':
        # Hind pair takes first load; forequarters rise into extension, then
        # compress under the rack as the hind limbs gather for the next beat.
        z = -.014-.064*cos(beat-1.29)
        pitch = -.036+.11*cos(beat-1.18)
        neck = -.639+.05*sin(beat-.5)
        head = -1.085+.064*sin(beat-1.13)
        tail = .13*sin(beat)
        ear -= 2
    elif key=='attack':
        # Collect, sight down the horns, spring straight ahead; no lateral
        # rotation from acquisition through recoil. Maximal drive at frame 57.
        y = curve((0,0),(.34,-.072),(.79,-.177),(.95,.193),(1.13,.047),(1.8,0))
        z = curve((0,0),(.25,.026),(.801,-.129),(.95,-.034),(1.09,-.079),(1.55,.012),(1.8,0))
        pitch = curve((0,0),(.23,.055),(.61,-.12),(.81,-.065),(.95,-.05),(1.095,-.124),(1.55,.022),(1.8,0))
        neck = curve((0,0),(.22,.12),(.657,-.57),(.817,-.62),(.95,-.525),(1.071,-.61),(1.58,.042),(1.8,0))
        head = curve((0,0),(.204,.157),(.681,-.913),(.80,-1.148),(.95,-1.24),(1.06,-1.004),(1.47,.135),(1.8,0))
        ear = head*2
        tail = curve((0,0),(.71,.31),(.98,-.28),(1.8,0))
    elif key=='hit':
        kick = curve((0,0),(.116,1),(.325,-.21),(.50,0))
        y,z,pitch = -.122*kick,-.083*kick,.084*kick
        neck,head,yaw,twist = .139*kick,.336*kick,-.244*kick,.23*kick
        jaw = .11*max(0,kick)
        ear = -2*kick
    elif key=='death':
        z = curve((0,0),(.16,-.135),(.5,-.646),(.85,-.71),(1.1,-.66))
        y = curve((0,0),(.31,-.17),(.78,-.04),(1.1,-.055))
        pitch = curve((0,0),(.31,-.104),(.64,.055),(.85,0))
        roll = curve((0,0),(.19,.086),(.44,.6),(.81,1.57),(.935,1.426),(1.1,1.516))
        neck = curve((0,0),(.15,.09),(.51,-.37),(.78,-.072),(1.1,-.15))
        head = curve((0,0),(.22,.19),(.44,-.53),(.82,-.17),(1.1,-.24))
        twist = -.87*roll
        yaw = -.145*roll
        jaw = .075*wolf.smoothstep(.18,.45,t)
    values = dict(pelvis_offset=Vector((-.28*roll,y,z)),pelvis_pitch=pitch*.66,
                  spine1_pitch=.41*pitch,spine2_pitch=.23*pitch,chest_pitch=-.30*pitch,
                  pelvis_roll=roll, neck1_pitch=(neck-pitch)*.55, neck2_pitch=(neck-pitch)*.45,
                  head_pitch=head-neck,head_yaw=yaw,head_roll=twist,jaw_open=jaw,
                  ear_l_roll=.09*ear,ear_r_roll=-.073*ear,tail1_pitch=-.29 if key=='run' else .055*ear,
                  tail2_pitch=.072*ear,tail3_pitch=.064*ear,tail4_pitch=.048*ear,
                  tail1_yaw=tail,tail2_yaw=.4*tail,tail3_yaw=.3*tail,tail4_yaw=.2*tail)
    return values


def hoof_target(chain,key,t):
    goal = wolf.PAW_REST[chain].copy()
    fore = chain.startswith('fore')
    roll = curl = slide = 0.
    contact = True
    if key in GAITS:
        gait = GAITS[key]
        duty = gait['duty']
        stride = gait['stride']
        q = (t/DURATIONS[key] - gait['contact_offsets'][chain]) % 1
        run = key=='run'
        advance = stride*(duty*.5-q)
        if q>duty:
            contact = False
            f = (q-duty)/(1-duty)
            # Continue sweeping aft through toe-off, fold the knee, extend
            # past the touchdown point and already sweep back on landing.
            arc = sin(pi*f)
            advance += stride*f*f*(3-2*f)
            if run:
                # Limit the free arc to the reach of a real leg.
                advance -= .132*sin(4*pi*f)*arc
            clearance = .36 if run else .186
            goal.z += clearance*arc**1.14*(1+.155*sin(tau*f))
            roll = -.92*arc*(1+.42*sin(tau*f)) if run else -.58*arc
            curl = arc*(1+.4*sin(tau*f))
        goal.y += advance + (.054 if fore else -.012)
        if fore:
            slide = advance*.45
    elif key=='attack' and chain=='fore_l':
        # A single scrape as the weight rocks back onto the haunches.
        q = wolf.smoothstep(.255,.711,t)
        goal.y += .128*sin(tau*q)
        goal.z += .142*sin(pi*q)**1.8
        roll = -.41*sin(pi*q)**2
        contact = not 0<q<1
    return goal,roll,curl,slide,contact


def solve(rig,chain,goal,roll,curl,parent):
    """Fixed-length three-link solve. Orient the cannon about the direct
    line to the fetlock; constrain its flexion to leave the hoof reachable
    by the remaining links. Fore elbow and hind stifle have opposite poles.
    """
    names = wolf.LEG_CHAINS[chain]
    upper,lower,cannon,pastern,toes = [rig.pose.bones[n] for n in names]
    a,b,c = [pb.bone.length for pb in (upper, lower, cannon)]
    hip = upper.matrix.translation
    delta = goal-hip
    ray = atan2(delta.y,-delta.z)
    d = delta.length
    fore = chain.startswith('fore')
    bend = (-.16-.93*curl) if fore else (.39-.79*curl)
    # cos(bend) >= (d² + c² - (a+b)²)/(2dc); ease out of hyperextension.
    limit = acos(min(1,max(-1,(d*d+c*c-(a+b-.005)**2)/(2*d*c))))
    bend = min(limit,max(-limit,bend))
    phi = ray+bend
    end = delta-Vector((0,c*sin(phi),-c*cos(phi)))
    dist = min(a+b-.002,end.length)
    knee = acos(min(1,max(-1,(dist*dist-a*a-b*b)/(2*a*b))))*(1 if fore else -1)
    first = atan2(end.y,-end.z)-atan2(b*sin(knee),a+b*cos(knee))
    for pb,angle in zip((upper,lower,cannon),(first,first+knee,phi)):
        rotation = angle-wolf.rest_angle(pb.name)
        wolf.set_axis_rotation(pb,rotation-parent)
        parent = rotation
    wolf.set_axis_rotation(pastern,roll-parent)
    wolf.set_axis_rotation(toes,-.16*curl)


def pose(rig,mesh,key,t):
    wolf.reset_pose(rig)
    values = motion(key,t)
    pitch = wolf.apply_torso(rig,values)
    goals = {chain:hoof_target(chain,key,t) for chain in wolf.LEG_CHAINS}
    for side,_ in SIDES:
        wolf.set_axis_rotation(rig.pose.bones['scapula_'+side],goals['fore_'+side][3])
    bpy.context.view_layer.update()
    if key=='death':
        for chain,names in wolf.LEG_CHAINS.items():
            s = 1 if chain.endswith('_l') else -1
            fold = wolf.smoothstep(0,.32+.052*s,t)
            angles = (-.58,.71,-1.66,.15,-.19) if chain.startswith('fore') else (.69,-.96,.35,-.31,.025)
            for i,(name,angle) in enumerate(zip(names,angles)):
                wolf.set_axis_rotation(rig.pose.bones[name],fold*(angle+s*.16/(i+1)))
        bpy.context.view_layer.update()
        shift = max(0,.004-wolf.mesh_min_z(mesh))
        wolf.set_pelvis_offset(rig,values['pelvis_offset']+Vector((0,0,shift)))
    else:
        for chain,(goal,roll,curl,slide,contact) in goals.items():
            parent = pitch+slide if chain.startswith('fore') else values['pelvis_pitch']
            solve(rig,chain,goal,roll,curl,parent)
            if key=='run' and not contact:
                # Gather with the forelegs passing outside the hind pair.
                # Incline about the shoulder only in flight, not during plant.
                fore = chain.startswith('fore')
                direction = -1 if chain.endswith('_l') else 1
                reach = goal.y-wolf.PAW_REST[chain].y
                gather = wolf.smoothstep(.02,.34,-reach if fore else reach)
                angle = direction*(.32 if fore else -.118)*curl*gather
                upper = rig.pose.bones[wolf.LEG_CHAINS[chain][0]]
                rest = upper.bone.matrix_local.to_quaternion()
                forward = Quaternion((1,0,0),-parent) @ Vector((0,1,0))
                upper.rotation_quaternion = Quaternion(rest.inverted() @ forward,angle) @ upper.rotation_quaternion
    bpy.context.view_layer.update()
    if key=='death':
        return 0
    return max(((rig.pose.bones[wolf.LEG_CHAINS[chain][3]].head-g[0]).length
                for chain,g in goals.items() if g[4]), default=0.)


def actions(rig,mesh):
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    clips, errors = [],{}
    for key,duration in DURATIONS.items():
        frames = round(FPS*duration)
        clip = bpy.data.actions.new(NAME+'_'+key.title())
        clip.use_fake_user = True
        rig.animation_data.action = clip
        error = 0
        for frame in range(frames+1):
            error = max(error,pose(rig,mesh,key,frame/FPS))
            for pb in rig.pose.bones:
                pb.keyframe_insert('rotation_quaternion',frame=frame)
                if pb.name=='pelvis':
                    pb.keyframe_insert('location',frame=frame)
        for layer in clip.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for point in curve.keyframe_points:
                            point.interpolation = 'LINEAR'
        clip.use_frame_range = True
        clip.frame_end = frames
        clips.append(clip)
        errors[key] = round(error,6)
        print(key,'stance error',error)
    return clips,errors


def measure(errors,shoulder):
    glb, raw = wolf.glb_document(OUT)
    access = glb['accessors']
    nodes = glb['nodes']
    joints = glb['skins'][0]['joints']
    names = [nodes[i]['name'] for i in joints]
    root = joints[names.index('root')]
    prim = glb['meshes'][0]['primitives']
    positions = [access[p['attributes']['POSITION']] for p in prim]
    lo = np.min([a['min'] for a in positions],axis=0)
    hi = np.max([a['max'] for a in positions],axis=0)
    assert len(glb['meshes'])==1 and len(glb['skins'])==1
    assert 1.3<hi[0]-lo[0]<1.7 and 1.8<hi[1]<2.1 and abs(lo[1])<.01
    assert all('bufferView' in im for im in glb['images']) and len(glb['images'])>=8
    assert all('emissiveTexture' in m and 'normalTexture' in m for m in glb['materials'][:2])
    assert all('WEIGHTS_0' in p['attributes'] and 'TEXCOORD_0' in p['attributes'] for p in prim)
    # Chunk lengths include padding; the buffer's byteLength need not.
    binary = 28+struct.unpack_from('<I',raw,12)[0]
    def samples(idx):
        a = access[idx]
        view = glb['bufferViews'][a['bufferView']]
        start = binary+view.get('byteOffset',0)+a.get('byteOffset',0)
        cols = {'VEC3':3,'VEC4':4}[a['type']]
        return np.frombuffer(raw,'<f4',a['count']*cols,start).reshape(-1,cols)
    channels = 0
    drift = 0.
    durations = {}
    for clip in glb['animations']:
        durations[clip['name']] = max(access[s['input']]['max'][0] for s in clip['samplers'])
        for ch in clip['channels']:
            target = ch['target']
            values = samples(clip['samplers'][ch['sampler']]['output'])
            if target['node']==root:
                channels += int(target['path']=='translation')
                drift = max(drift,float(np.ptp(values,axis=0).max()))
            if clip['name'].endswith(('_Run','_Walk','_Idle')):
                assert np.allclose(values[0],values[-1],atol=.0001)
    assert drift<.00001 and len(durations)==6
    clips = {}
    for key,expected in DURATIONS.items():
        name = NAME+'_'+key.title()
        assert abs(durations[name]-expected)<.001
        entry = dict(name=name,duration=durations[name],loop=key in ('idle','walk','run'))
        if key in GAITS:
            entry.update(GAITS[key],speed=round(GAITS[key]['stride']/expected,3))
        if key=='attack':
            entry.update(impact=.95,impact_frame=57)
        clips[key] = entry
    data = dict(asset=OUT.name,mob=MOB,display='Brimstone ram',skeleton=NAME+'Armature/Skeleton3D',
                bone_names=names,bone_count=len(names),unit='metres',forward=[0,0,-1],up=[0,1,0],
                rest_bounds_min=lo.tolist(),rest_bounds_max=hi.tolist(),shoulder_height=shoulder,
                head_rest=[0,1.385,-1.105],head_radius=.32,head_half=.16,aim_height=1.0,
                mesh_triangles=sum(access[p['indices']]['count']//3 for p in prim),
                mesh_vertices=sum(p['count'] for p in positions),materials=[m['name'] for m in glb['materials']],
                embedded_images=len(glb['images']),atlas_size=1024,clips=clips,animations=durations,
                authoring_fps=FPS,root_translation_channels=channels,root_translation_drift=drift,
                max_stance_target_error_m=errors,seed=SEED,blender=bpy.app.version_string,
                source='Original ram mesh, materials and motion; repository wolf joint hierarchy and pose helpers, forest mesh and atlas helpers. No external inputs.',
                license='CC BY-NC-SA 4.0 (LICENSE.md section 3)',sha256=hashlib.sha256(raw).hexdigest(),
                reproducer='blender -b --python-exit-code 1 -P tools/prepare_brimstone_ram.py')
    OUT.with_suffix('.json').write_text(json.dumps(data,indent=2)+'\n',encoding='utf8')
    print(NAME, data['mesh_triangles'], 'triangles',hi-lo,'m',durations)


def main():
    WORK.mkdir(exist_ok=True,parents=True)
    OUT.parent.mkdir(exist_ok=True,parents=True)
    wolf.reset_scene()
    rig = skeleton()
    mesh,shoulder = geometry()
    for v in mesh.data.vertices:
        assert 1<=len(v.groups)<=4 and abs(sum(g.weight for g in v.groups)-1)<.0001
    texture(mesh)
    forest.skin_to_rig(mesh,rig)
    clips,errors = actions(rig,mesh)
    wolf.setup_nla_and_export(rig,clips,OUT)
    measure(errors,shoulder)


if __name__=='__main__':
    main()
