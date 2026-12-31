"""Split skirts, articulated leg harness, footwear and finger-weighted gloves."""
from math import cos, pi, sin, tau
from pathlib import Path

import numpy as np
from mathutils import Vector

from armor_cut import SIDES, arm, between, leg, lerp, profile, roundel, smooth
from armor_coats import samples, seal
from glb_animation_merge import read_glb


HANDS = Path(__file__).resolve().parents[1]/'assets/characters/armor/ironwood_naked.glb'


def glove_pattern():
    """Use the actual articulated hand, including the thumb web, as the last.

    Only the outer hand and a short wrist overlap are retained. Keep the
    four-way skin and UV islands, not the body's colour or surface normals.
    """
    doc, buf = read_glb(HANDS)
    joints = [doc['nodes'][i]['name'] for i in doc['skins'][0]['joints']]
    mesh = next(m for m in doc['meshes'] if m['name'] == 'Armor_Naked_Hands')
    prim, = mesh['primitives']

    def read(key):
        acc = doc['accessors'][key]
        view = doc['bufferViews'][acc['bufferView']]
        offset = view.get('byteOffset', 0) + acc.get('byteOffset', 0)
        width = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[acc['type']]
        dtype = np.dtype({5126: '<f4', 5125: '<u4', 5123: '<u2', 5121: 'u1'}[acc['componentType']])
        return np.ndarray((acc['count'], width), dtype=dtype, buffer=buf, offset=offset,
                          strides=(view.get('byteStride', width*dtype.itemsize), dtype.itemsize))
    pos, normal, uv, ids, weights = [read(prim['attributes'][channel]) for channel in
                                     ('POSITION', 'NORMAL', 'TEXCOORD_0', 'JOINTS_0', 'WEIGHTS_0')]
    tris = read(prim['indices']).reshape(-1, 3)
    tris = tris[np.abs(pos[tris, 0]).max(axis=1) >= .64]
    pattern = []
    remap = {}
    for idx in np.unique(tris):
        remap[idx] = len(pattern)
        p = Vector(pos[idx])*1000
        n = Vector(normal[idx])
        skin = {joints[i]: float(w) for i, w in zip(ids[idx], weights[idx]) if w > 0}
        pattern.append((p, n, (float(uv[idx, 0])*5, -float(uv[idx, 1])*5), skin))
    return pattern, [tuple(remap[i] for i in face) for face in tris]


def gloves(c, kind, pattern):
    vertices, faces = pattern
    for p, normal, _, skin in vertices:
        c.vertex(p + normal*lerp(4, 2.1, smooth(755, 835, abs(p.x))), skin)
    for face in faces:
        p, n, _, _ = vertices[face[0]]
        mat = 'leather_dark'
        if kind == 'mail' and n.y > -.25:
            mat = 'mail'
        elif kind == 'leather' and n.y > -.25:
            mat = 'leather'
        elif kind == 'cloth' and abs(p.x) < 798:
            mat = 'cloth_dark'
        c.face(mat, face, [vertices[i][2] for i in face])
    for sign, side in SIDES:
        bind = arm(side)
        def cuff(t, x, add=0):
            r, y = profile([(531, 79, 1443), (564, 75, 1443), (622, 61, 1445),
                            (682, 47, 1448), (711, 44, 1447)], x)
            return Vector((sign*x, y+(r+add)*sin(t), -66+(r*.94+add)*cos(t)))
        levels = [538, 546, 564, 604, 636, 668, 690, 707]
        c.sweep('plate_dark' if kind == 'plate' else kind, bind, levels, cuff,
                n=20, flip=sign > 0)
        for x in (553, 672):
            c.sweep('leather_dark' if kind in ('leather', 'mail') else 'trim', bind,
                    [x-12, x, x+12], lambda t, h: cuff(t, h, 6), n=20, flip=sign > 0)
        if kind == 'cloth':
            for i in range(4):
                c.sweep('cloth' if i % 2 else 'cloth_dark', bind, [0, .18, .83, 1],
                        lambda t, h: cuff(t, 561 + 27*i + 34*h + 13*cos(t+i), 4+h*4),
                        n=20, flip=sign > 0)
        elif kind != 'mail':
            def splint(t, h):
                return cuff(t, 566 + 90*h - 39*sin(t)**6*(1-h), 11 + 5*cos(t*4))
            c.sweep('plate' if kind == 'plate' else 'leather', bind, [0, .1, .5, 1],
                    splint, n=16, arc=(.24, pi-.24), flip=sign > 0)
            c.cord('brass', bind, [splint(t, 0) for t in samples(.24, pi-.24, 16)], 3)
        seal(c, bind, cuff(pi/2, 609, 17 if kind in ('plate', 'leather') else 8),
             (0, 1, 0), 15, 'plate_dark' if kind == 'plate' else 'leather')
        if kind != 'plate':
            continue
        # Three overlapping dorsal lames, with separate short knuckle caps
        # bound to the first phalanx so the fingers can still curl fully.
        for i in range(3):
            c.sweep('plate', bind, [0, .12, .84, 1],
                    lambda t, v: (sign*(689+30*i+41*v+5*sin(t)),
                                  1445+(41-i*2+4*v)*sin(t), -58+(.94+v*.08)*(44+i*6)*cos(t)),
                    n=12, arc=(.08, pi-.08), flip=sign > 0)
        for finger, x, z in [('index', 798, -29), ('middle', 796, -53),
                             ('ring', 789, -78), ('pinky', 778, -100)]:
            for i in range(2):
                bone = f'{finger}_0{i+1}_{side}'
                c.sweep('steel_edge', bone, [0, 5, 27, 33],
                        lambda t, h: (sign*(x+i*32+h), 1449+(21-2*i+2*cos(h*.12))*sin(t),
                                      z+13*cos(t)), n=7, arc=(.16, pi-.16), flip=sign > 0)


# Surface below a fitted trouser, with axes following the actual knee and
# ankle. The thigh meets the seat under the belt rather than at the crotch.
HOSE = [(82, 47, 57, -81), (143, 46, 54, -78), (220, 53, 57, -71),
        (312, 63, 68, -60), (378, 70, 80, -53), (445, 67, 76, -47),
        (506, 64, 67, -36), (544, 68, 73, -34), (588, 69, 75, -36),
        (682, 79, 88, -35), (769, 87, 98, -38), (865, 93, 106, -40),
        (932, 91, 116, -43), (990, 82, 109, -33)]


def hose(sign, t, y, extra=0):
    w, d, z = profile(HOSE, y)
    return roundel(t, y, w+extra, d+extra, z, sign*91)


def skirt(c, kind, sign, side):
    # Each quarter follows its own thigh, then the calf near the boot. No
    # triangles bridge the split when the knees go in opposite directions.
    cloth = kind == 'cloth'
    def bind(p):
        if p.y > 668:
            return between('thigh_'+side, 'pelvis', smooth(685, 978, p.y))
        return between('calf_'+side, 'thigh_'+side, smooth(240, 640, p.y))
    for face in (0, pi):
        def fold(t, v):
            shred = (44*abs(sin(t*13.5 + face)) + 26*abs(cos(t*21.0))) if cloth else 0.
            hem = (174 if cloth else 697) + (78 if cloth else 29)*abs(sin(t*3.6)) + shred
            if face == pi:
                hem -= 38 if cloth else 12
            y = lerp(hem, 1006, v)
            a = face + sign*(.07 + t*(1.53 if cloth else 1.49))
            r = (14 if cloth else 4)*cos(t*22+v*2)*(.9-.6*v)
            w = lerp(302 if cloth else 223, 186, v) + r
            d = lerp(212 if cloth else 159, 146, v) + r
            return roundel(a, y, w, d, -37)
        height = [0, .035, .08, .17, .3, .48, .62, .74, .85, .93, 1] if cloth else [0, .12, .4, .7, 1]
        c.sweep(kind, bind, height, fold, n=21, arc=(0, 1), flip=sign < 0)
        def hem(t, v):
            p = fold(t, v)
            return p+Vector((p.x, 0, p.z+37)).normalized()*4
        c.sweep('trim' if cloth else 'leather_dark', bind, [0, .035 if cloth else .12],
                hem, n=21, arc=(0, 1), flip=sign < 0)
        c.cord('brass' if cloth else 'leather', bind, [fold(0, h) for h in height], 4)
        if cloth:
            for i in (0, 1, 2):
                p = fold(i*.415, 0)
                c.cord('cloth_dark', bind, [p, p+Vector((2, -38, 3)), p+Vector((8, -76, -4))], [10, 7, 1])


def legs(c, kind):
    plate = kind == 'plate'
    if kind != 'leather':
        c.rings('leather_dark' if plate else 'cloth_dark' if kind == 'cloth' else 'mail', 'pelvis',
                [(839, 163, 108, -39), (875, 182, 130, -38), (945, 178, 137, -34),
                 (1005, 167, 132, -30), (1054, 152, 112, -24)])
    for sign, side in SIDES:
        bind = leg(side)
        if kind != 'leather':
            c.sweep('cloth_dark' if kind == 'cloth' else 'mail', bind,
                    [r[0] for r in HOSE], lambda t, y: hose(sign, t, y), n=22)
        if kind in ('cloth', 'mail'):
            skirt(c, kind, sign, side)
        if kind == 'cloth':
            continue
        for h in ([632, 782] if kind == 'leather' else [309, 463, 623]):
            c.sweep('leather_dark', bind, [h-16, h-12, h+12, h+16],
                    lambda t, y: hose(sign, t, y+sign*16*sin(t), 9 if kind != 'leather' else 12), n=20)
            t = .76*sign
            c.stud('brass', bind, hose(sign, t, h+10, 15), (sin(t), 0, cos(t)), 8)
        if kind == 'mail':
            continue
        for i in range(3 if plate else 2):
            def tasset(t, v):
                y = 646 + i*86 + v*155 - 38*max(0, cos(t-.6*sign))**4
                return hose(sign, t, y, (13 if plate else 16) + 12*(1-v) + 4*cos(5*t))
            a = -.56 if sign > 0 else -2.63
            b = 2.63 if sign > 0 else .56
            c.sweep(kind if not i % 2 else kind+'_dark', bind, [0, .08, .45, .86, 1],
                    tasset, n=20, arc=(a, b))
            c.cord('brass' if plate else 'leather_dark', bind, [tasset(t, 0) for t in samples(a, b, 20)], 4)
            for angle in (a+.17, b-.17, .6*sign):
                c.stud('brass', bind, tasset(angle, .15), (sin(angle), 0, cos(angle)), 6)
        for s in [1, -1] if plate else [1]:
            c.stud('plate_dark' if plate else 'leather_dark', bind, (sign*91, 546, -34+s*63),
                   (0, 0, s), 84 if plate else 77, 1.12, 12, 42)
        seal(c, bind, (sign*91, 547, 73), (0, 0, 1), 36 if plate else 24, kind)
        if plate:
            def greave(t, y):
                return hose(sign, t, y + 28*cos(t)*smooth(396, 497, y), 9+12*max(0, cos(t))**10)
            c.sweep('plate', bind, [139, 167, 219, 290, 373, 446, 490], greave, n=20, arc=(-1.87, 1.87))
            c.cord('brass', bind, [greave(0, y) for y in [139, 167, 219, 290, 373, 446, 490]], 4)


def feet(c, kind):
    plate = kind == 'plate'
    for sign, side in SIDES:
        def bind(p):
            if p.y > 78:
                return between('foot_'+side, 'calf_'+side, smooth(78, 173, p.y))
            return between('foot_'+side, 'ball_'+side, smooth(19, 91, p.z))
        def boot(t, h, offset=0):
            # Rounded square toe, narrower heel and lowered vamp.
            w, depth, z = profile([(2, 64, 159, 14), (15, 66, 161, 14), (24, 63, 157, 14),
                                   (55, 62, 151, 14), (80, 59, 135, 1), (115, 58, 95, -41),
                                   (150, 59, 74, -68), (203, 61, 69, -71), (288, 71, 79, -64),
                                   (343, 76, 87, -56), (457, 85, 109, -49), (526, 90, 122, -47)], h)
            a, b = sin(t), cos(t)
            shape = 1+.13*sin(2*t)**2*smooth(140, 70, h)
            heel = 1-.16*max(-b, 0)*smooth(140, 70, h)
            return Vector((sign*94 + a*(w+offset)*shape*heel,
                           h - 31*max(0, b)**2*smooth(24, 80, h)*smooth(155, 80, h),
                           z+b*(depth+offset)*shape))
        if kind != 'leather':
            # Return the sole under the foot. Small final ring closes the
            # centre without collapsing an entire row of tangent frames.
            c.sweep('leather_dark', bind, [2, 5, 15, 19, 24], lambda t, h: boot(t, h, 3), n=24)
            base = len(c.points)-24*5
            c.face('leather_dark', tuple(reversed(range(base, base+24))),
                   [(sin(tau*j/24)*.2, cos(tau*j/24)*.5) for j in reversed(range(24))])
            height = 195 if plate else 263 if kind == 'mail' else 334
            c.sweep('leather' if kind != 'mail' else 'mail', bind,
                    [17, 28, 52, 73, 91, 116, 147, 172, height], boot, n=24)
        else:
            height = 481
        for level in ([159, 291, height] if kind == 'leather' else [139, height]):
            def cuff(t, y):
                return boot(t, y+cos(t)*11, 13 if kind == 'leather' else 8)
            c.sweep('cloth' if kind == 'cloth' else 'plate_dark' if plate else 'leather_dark', bind,
                    [level-29, level-21, level+7, level+11], cuff, n=24)
            c.sweep('trim' if kind != 'leather' else 'leather', bind, [level-16, level+6],
                    lambda t, y: cuff(t, y)+Vector((3*sin(t), 0, 3*cos(t))), n=24)
            seal(c, bind, cuff(sign*.69, level), (sign*.6, 0, .8), 12, 'plate' if plate else 'leather')
        if plate:
            for i in range(5):
                def lame(t, v):
                    z = 175 - 38*i - 51*v
                    x = 70 - 24*smooth(134, 176, z)
                    top = 39 + 94*smooth(180, -19, z)
                    return (sign*94+x*sin(t), 22+(top+10*(1-v))*cos(t), z)
                c.sweep('plate' if i % 2 else 'plate_dark', bind, [0, .08, .55, 1],
                        lame, n=14, arc=(-1.55, 1.55))
                c.cord('steel_edge', bind, [lame(t, 0) for t in samples(-1.55, 1.55, 14)], 3.8)
                for t in (-1.16, 1.16):
                    c.stud('brass', bind, lame(t, .25), (sin(t), cos(t), 0), 5)
        elif kind == 'cloth':
            for i in range(3):
                c.sweep('cloth_dark' if i == 1 else 'cloth', bind, [0, .85, 1],
                        lambda t, v: boot(t, 155+50*i+62*v+17*sin(t+i), 6+4*v), n=24)
        elif kind == 'leather':
            # Spat over the original tall riding boot; clasp on the outer edge.
            c.sweep('leather', bind, [288, 331, 383, 430, 466],
                    lambda t, h: boot(t, h, 9+5*cos(7*t)), n=18, arc=(-1.4, 1.4))
            for s in (-1, 1):
                c.cord('brass', bind, [boot(s*.66, h, 14) for h in (289, 331, 383, 430, 466)], 3)
