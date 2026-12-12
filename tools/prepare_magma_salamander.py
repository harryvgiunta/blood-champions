"""Magma salamander. Run: blender -b --python-exit-code 1 -P tools/prepare_magma_salamander.py

Original geometry, maps and motion. Blender + bundled NumPy only. Coordinates
here are metres, +Y toward the prey, Z up; the forest exporter converts once.
"""
from __future__ import annotations

import hashlib
import json
from math import cos, pi, radians, sin, sqrt, tau
from pathlib import Path
import sys
from types import SimpleNamespace

import bpy
import numpy as np
from mathutils import Quaternion, Vector as V

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import forest_surface
import prepare_forest_mobs as forest

MOB = 'magma_salamander'
PREFIX = 'MagmaSalamander'
WORK = TOOLS.parent / '.runtime' / MOB
OUTPUT = TOOLS.parent / 'assets/characters/sanctuary' / f'ironwood_{MOB}.glb'
FPS = 60
STRIDE = dict(walk=.84, run=1.35)
DUTY = dict(walk=.57, run=.38)
CLIPS = dict(idle=dict(duration=2.5, loop=True), walk=dict(duration=.6, loop=True),
             run=dict(duration=.3, loop=True), attack=dict(duration=58/FPS, loop=False, impact=.36),
             hit=dict(duration=.4, loop=False), death=dict(duration=1.1, loop=False))
SIDES = [('l', -1), ('r', 1)]
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))


def maps(kind, size):
    """Shared UV tiles: ventral heat, vitreous growth lines and pebbled skin."""
    v, u = np.mgrid[:size, :size].astype(np.float32) / (size-1)
    rng = np.random.default_rng(431)

    def noise(n):
        field = rng.random((n, n), dtype=np.float32)
        i, j = np.floor(u*n).astype(int), np.floor(v*n).astype(int)
        x, y = u*n-i, v*n-j
        x, y = x*x*(3-2*x), y*y*(3-2*y)
        return sum(field[(j+b) % n, (i+a) % n] * wx * wy
                   for a, wx in enumerate([1-x, x]) for b, wy in enumerate([1-y, y]))

    grain = noise(128)
    swirl = .54*noise(5)+.29*noise(13)+.17*noise(43)
    emit = None

    def ramp(low, high, t):
        return np.array(low)+(np.array(high)-low)*np.clip(t, 0, 1)[..., None]

    if kind == 'Glass':
        # Nested chevrons follow the raised keel, sharpening into a pale cut
        # lip. Only the broken hairline under that lip carries heat.
        d = np.minimum(np.minimum(u, 1-u), np.minimum(1-v, v))
        edge = d+.013*(grain-.5)+.026*(swirl-.5)
        agate = v+.26*abs(2*u-1)**1.5+.085*swirl
        bands = (.5+.5*np.cos(130*agate))**6
        ridge = np.exp(-((u-.5)*26)**2)
        rim = np.exp(-((edge-.036)*51)**2)
        f = .61*swirl+.13*bands+.21*ridge+.47*rim+.10*grain
        color = ramp([.024, .021, .054], [.35, .265, .47], f**1.55)
        height = .31*swirl+.025*grain+.052*bands+.19*rim+.2*ridge
        rough = .19+.17*swirl+.09*bands-.09*rim
        ember = np.exp(-((edge-.018)*74)**2)*np.clip((swirl-.4)*6, 0, 1)
        lip = np.exp(-((v-.82+.075*abs(2*u-1)**1.4+.027*(swirl-.5))*39)**2)
        ember = np.maximum(ember, lip*np.clip(2.5*swirl-.48, 0, 1))
        emit = ember[..., None]*[1., .35, .027]
    elif kind in ('Vents', 'Scales'):
        # Warped periodic cellular field; smooth raised scale centres with
        # lower, brighter tissue in the interstices.
        n = 22 if kind == 'Scales' else 31
        a, b = n*u+.37*swirl, n*v+.24*noise(8)
        i, j = np.floor(a).astype(int), np.floor(b).astype(int)
        offsets = .16+.68*rng.random((2, n, n))
        first = second = np.full_like(a, 9.)
        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                dx, dy = offsets[:, (j+dj) % n, (i+di) % n]
                dist = (a-i-di-dx)**2+(b-j-dj-dy)**2
                second = np.minimum(second, np.maximum(first, dist))
                first = np.minimum(first, dist)
        cells = np.tanh((np.sqrt(second)-np.sqrt(first))*8)
        height = cells*.34+swirl*.32+grain*.078
        rough = .34+.24*swirl-.08*cells
        if kind == 'Scales':
            color = ramp([.046, .022, .057], [.34, .19, .27], (.42*cells+.87*swirl-.26)**2)
            emit = ((1-cells)**2*np.clip(5*(swirl-.53), 0, 1))[..., None]*[.89, .21, .013]
        else:
            heat = np.clip(1.22*swirl+.31*(1-cells)-.11, 0, 1)
            color = ramp([.26, .019, .026], [1., .38, .029], heat)
            emit = ramp([.60, .052, .004], [1., .53, .049], heat**1.45)
    else:  # smoke-stained keratin
        flutes = .5+.5*np.sin(119*u+5*swirl)
        height = .15*flutes+.25*swirl
        color = ramp([.20, .066, .103], [1, .88, .62], .97*v+.15*flutes+.18*swirl)
        rough = .28+.16*grain
    normal = forest_surface.normal_map(height[::-1], 1.6)[::-1]
    return dict(albedo=color, roughness=rough, normal=normal, emission=emit)


def material(kind):
    mat = bpy.data.materials.new(PREFIX+'_'+kind)
    mat.use_nodes = True
    mat.use_backface_culling = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes['Principled BSDF']
    if kind in ('Void', 'Eye'):
        eye = kind == 'Eye'
        bsdf.inputs['Base Color'].default_value = (.96, .26, .01, 1) if eye else (.005, .001, .008, 1)
        bsdf.inputs['Roughness'].default_value = .19 if eye else .4
        if eye:
            bsdf.inputs['Emission Color'].default_value = (1, .37, .012, 1)
            bsdf.inputs['Emission Strength'].default_value = 2.7
        return mat
    size = dict(Glass=512, Vents=512, Scales=512, Fang=128)[kind]
    for key, pixels in maps(kind, size).items():
        if pixels is None:
            continue
        node = nodes.new('ShaderNodeTexImage')
        node.image = forest.new_image(mat.name+'_'+key, size, np.clip(pixels, 0, 1),
                                      key in ('normal', 'roughness'), WORK)
        if key == 'normal':
            normal = nodes.new('ShaderNodeNormalMap')
            links.new(node.outputs['Color'], normal.inputs['Color'])
            links.new(normal.outputs['Normal'], bsdf.inputs['Normal'])
        else:
            socket = dict(albedo='Base Color', roughness='Roughness', emission='Emission Color')[key]
            links.new(node.outputs['Color'], bsdf.inputs[socket])
            if key == 'emission':
                bsdf.inputs['Emission Strength'].default_value = dict(Glass=.78, Vents=1.36, Scales=.59)[kind]
    return mat


class Skin:
    """Indexed ring lofts. Keep loop UVs independent of the welded surface."""
    def __init__(self):
        self.verts, self.weights, self.faces, self.uvs, self.slots = [], [], [], [], []
        self.materials = ['Scales', 'Glass', 'Vents', 'Eye', 'Void', 'Fang']

    def point(self, p, weights):
        self.verts.append(V(p))
        self.weights.append({weights: 1} if isinstance(weights, str) else weights)
        return len(self.verts)-1

    def face(self, indices, mat, uv):
        self.faces.append(indices)
        self.slots.append(self.materials.index(mat))
        self.uvs.append(dict(zip(indices, uv)))

    def connect(self, a, b, mat, v0, v1, skip=(), us=None):
        n = len(a)
        for i in range(n):
            if i in skip:
                continue
            j = (i+1) % n
            l, r = (i/n, (i+1)/n) if us is None else us[i:i+2]
            self.face((a[i], a[j], b[j], b[i]), mat,
                      [(l, v0), (r, v0), (r, v1), (l, v1)])

    def cap(self, ring, mat):
        self.face(ring, mat, [(.5+.47*cos(tau*i/len(ring)), .5+.47*sin(tau*i/len(ring)))
                              for i in range(len(ring))])

    def loft(self, rows, mat, weight, us=None, vs=None):
        prev = None
        for j, row in enumerate(rows):
            ring = [self.point(p, weight(p, j) if callable(weight) else weight) for p in row]
            v = vs[j] if vs else j/(len(rows)-1)
            if prev is None:
                self.cap(ring, mat)
            else:
                self.connect(prev, ring, mat, last, v, us=us)
            last, prev = v, ring
        self.cap(prev, mat)

    def sweep(self, path, radii, mat, weight, sides=10, up=Z):
        path = list(map(V, path))
        rows = []
        for j, (p, radius) in enumerate(zip(path, radii)):
            t = (path[min(j+1, len(path)-1)]-path[max(j-1, 0)]).normalized()
            a = t.cross(up).normalized()
            up = a.cross(t)
            w, h = radius if isinstance(radius, tuple) else (radius, radius)
            rows.append([p+w*a*cos(tau*i/sides)+h*up*sin(tau*i/sides) for i in range(sides)])
        self.loft(rows, mat, weight)

    def finish(self):
        obj = forest.link_mesh(PREFIX+'Body', self.verts, self.faces)
        mesh = obj.data
        for name in self.materials:
            mesh.materials.append(material(name))
        uv = mesh.uv_layers.new(name='UVMap')
        for face in mesh.polygons:
            face.material_index = self.slots[face.index]
            for loop in face.loop_indices:
                uv.data[loop].uv = self.uvs[face.index][mesh.loops[loop].vertex_index]
        groups = {bone: obj.vertex_groups.new(name=bone) for bone in forest.DEFORM}
        for index, weights in enumerate(self.weights):
            for bone, w in weights.items():
                if w > 0:
                    groups[bone].add([index], w, 'REPLACE')
        return obj


# Stations along the spinal axis: y, half breadth, belly, back. The last
# stations flatten into the palate; the mandible closes up against it.
PROFILE = [(-1.56, .004, .114, .122), (-1.45, .027, .081, .144),
           (-1.27, .047, .067, .16), (-1.05, .071, .079, .214),
           (-.81, .099, .11, .296), (-.58, .146, .144, .407),
           (-.42, .191, .153, .459), (-.30, .214, .146, .491),
           (-.16, .205, .136, .506), (0., .218, .115, .54),
           (.17, .243, .117, .553), (.30, .228, .139, .558),
           (.39, .186, .176, .545), (.47, .155, .235, .537),
           (.54, .182, .312, .551), (.59, .216, .37, .568),
           (.665, .238, .387, .574), (.735, .212, .393, .553),
           (.806, .177, .392, .517), (.88, .149, .394, .495),
           (.93, .109, .40, .486), (.956, .048, .414, .466), (.96, .018, .425, .452)]


def section(y):
    for a, b in zip(PROFILE, PROFILE[1:]):
        if y <= b[0]:
            t = max(0., (y-a[0])/(b[0]-a[0]))
            return [x+(z-x)*t for x, z in zip(a[1:], b[1:])]
    return PROFILE[-1][1:]


def surface(y, angle, lift=0.):
    w, low, high = section(y)
    h = .5*(high-low)
    # Broad snout, flat at the bite plane instead of an oval muzzle.
    e = 1-.37*forest.smoothstep(.5, .68, y)
    def convex(x):
        return abs(x)**e if x > 0 else -abs(x)**e
    return V(((w+lift)*convex(sin(angle)), y, low+h+(h+lift)*convex(cos(angle))))


TAIL = [-.36, -.51, -.66, -.81, -.96, -1.11, -1.26, -1.41, -1.56]
AXIAL = [(y, f'tail_{i+1:02}') for i, y in reversed(list(enumerate(TAIL[:-1])))]
AXIAL += [(-.27, 'pelvis'), (-.065, 'spine_01'), (.095, 'spine_02'), (.265, 'chest'),
          (.43, 'neck_01'), (.545, 'head')]


def blend(a, b, t):
    return {a: 1-t, b: t}


def axial(y):
    for (ya, a), (yb, b) in zip(AXIAL, AXIAL[1:]):
        if y <= yb:
            return blend(a, b, forest.smoothstep(ya, yb, y))
    return 'head'


def limb(sign, front):
    s = 1 if front else -1
    return (V((.173*sign, s*.30, .317)), V((.448*sign, s*.094, .224)),
            V((.525*sign, s*.337, .072)))


def skeleton():
    joints, parents = {}, {}
    def bone(name, parent, a, b):
        joints[name] = (V(a), V(b))
        parents[name] = (parent, False)
    chain = [('pelvis', -.30, .315), ('spine_01', -.16, .324), ('spine_02', .02, .339),
             ('chest', .18, .349), ('neck_01', .37, .376), ('head', .677, .457), ('nose', .934, .451)]
    parent = 'root'
    for (name, y, z), (_, y2, z2) in zip(chain, chain[1:]):
        bone(name, parent, (0, y, z), (0, y2, z2))
        parent = name
    bone('jaw', 'head', (0, .58, .383), (0, .928, .365))
    parent = 'pelvis'
    for i, (a, b) in enumerate(zip(TAIL, TAIL[1:])):
        name = f'tail_{i+1:02}'
        bone(name, parent, (0, a, sum(section(a)[1:])*.5), (0, b, sum(section(b)[1:])*.5))
        parent = name
    for side, sign in SIDES:
        for front in (True, False):
            tag = ('front_' if front else 'hind_')+side
            hip, joint, ankle = limb(sign, front)
            toe = ankle + V((sign*.052, .07 if front else .028, -.043))
            bone('upper_'+tag, 'chest' if front else 'pelvis', hip, joint)
            bone('lower_'+tag, 'upper_'+tag, joint, ankle)
            bone('paw_'+tag, 'lower_'+tag, ankle, toe)
            bone('toes_'+tag, 'paw_'+tag, toe, toe+(toe-ankle).normalized()*.088)
    forest.JOINTS, forest.PARENTS, forest.DEFORM = joints, parents, list(joints)
    rig = forest.build_armature()
    rig.name = rig.data.name = PREFIX+'Armature'
    return rig


def anatomy(skin):
    # Four 4x4 cutouts; the 16 perimeter vertices become the first loop
    # of the upper arms and thighs. There is no hidden inner limb cap.
    stations = sorted(set([row[0] for row in PROFILE if abs(abs(row[0])-.30) > .101] +
                          [round(.05*i, 2) for i in range(-29, 11)]))
    holes = [(stations.index(y), 16+8*s) for y in (-.30, .30) for _, s in SIDES]
    rows = []
    for j, y in enumerate(stations):
        ring = [skin.point(surface(y, tau*(i/32-.5)), axial(y))
                if not any(abs(k-j)<2 and abs(l-i)<2 for k, l in holes) else None for i in range(32)]
        if j:
            skip = {i for k, l in holes if k-2 < j <= k+2 for i in range(l-2, l+2)}
            skin.connect(rows[-1], ring, 'Vents' if y <= .54 else 'Scales', stations[j-1], y, skip)
        rows.append(ring)
    skin.cap(rows[0], 'Scales')
    skin.cap(rows[-1], 'Scales')
    for side, s in SIDES:
        for front in (True, False):
            k, l = stations.index(.30 if front else -.30), 16+8*s
            # Start at the front, then walk round the top of each socket.
            edge = []
            for i in range(16):
                a = cos(i*tau/16)
                b = sin(i*tau/16)
                d = 2 / max(abs(a), abs(b))
                edge.append(rows[k+round(a*d)][l-s*round(b*d)])
            leg(skin, front, side, s, edge)


def leg(skin, front, side, s, edge):
    tag = ('front_' if front else 'hind_')+side
    upper, lower, paw, toes = [p+tag for p in ('upper_', 'lower_', 'paw_', 'toes_')]
    hip, elbow, wrist = limb(s, front)
    # Parallel-transport the two axes around the flexed elbow and wrist.
    out = V((s, 0, 0))
    a, b = (elbow-hip).normalized(), (wrist-elbow).normalized()
    heading = radians(32 if front else 70)
    ahead = V((s*sin(heading), cos(heading), 0))
    width = V((s*cos(heading), -sin(heading), 0))
    palm = wrist+ahead*.078-Z*.043
    factor = 1 if front else 1.10
    loops = [(hip.lerp(elbow, .28), out.lerp(a, .57), .106, .107, blend('chest' if front else 'pelvis', upper, .66)),
             (hip.lerp(elbow, .50), a, .094, .10, upper),
             (hip.lerp(elbow, .71), a, .072, .077, upper),
             (hip.lerp(elbow, .86), a.lerp(b, .22), .065, .07, blend(upper, lower, .13)),
             (elbow, a.lerp(b, .5), .069, .069, blend(upper, lower, .5)),
             (elbow.lerp(wrist, .18), a.lerp(b, .8), .066, .069, blend(upper, lower, .9)),
             (elbow.lerp(wrist, .33), b, .074, .071, lower),
             (elbow.lerp(wrist, .56), b, .064, .06, lower),
             (elbow.lerp(wrist, .8), b, .051, .046, blend(lower, paw, .08)),
             (wrist, b.lerp(ahead, .28), .046, .045, blend(lower, paw, .68)),
             (wrist+ahead*.039-Z*.031, ahead, .062, .034, paw),
             (palm, ahead, .078, .025, blend(paw, toes, .47)),
             (palm+ahead*.031, ahead, .057, .017, toes),
             (palm+ahead*.044, ahead, .029, .009, toes)]
    for j, (p, t, w, h, weight) in enumerate(loops):
        axis = s*Z.cross(t).normalized()
        up = s*t.normalized().cross(axis)
        ring = [skin.point(p+factor*(w*axis*cos(tau*i/16)+h*up*sin(tau*i/16)), weight) for i in range(16)]
        skin.connect(edge, ring, 'Vents' if j in (4, 9) else 'Scales', j/14, (j+1)/14)
        edge = ring
    skin.cap(edge, 'Scales')
    # Sculpted flexor shields sweep towards the elbow, then down each shin.
    for start, end, bone, radius in [(hip.lerp(elbow, .21), elbow, upper, .103*factor),
                                     (elbow.lerp(wrist, .12), wrist, lower, .073*factor)]:
        for j in range(2):
            p = start.lerp(end, .08+.4*j)
            q = start.lerp(end, .69+.29*j)
            up = ((q-p).cross(Z)).cross(q-p).normalized()
            h = radius*(.7-.18*j)
            skin.sweep([p+up*h*.48, p.lerp(q, .31)+up*h, p.lerp(q, .73)+up*h, q+up*h*1.35],
                       [(h*.88, h*.44), (h*1.34, h*.71), (h, h*.53), (h*.14, h*.126)], 'Glass', bone, 12)
    for j, angle in enumerate((-52, -17, 16, 53)):
        t = radians(angle)
        direction = ahead*cos(t)+width*sin(t)
        root = palm+width*(j-1.5)*.033
        tip = root+direction*(.084 if j in (0, 3) else .124)
        skin.sweep([root, root.lerp(tip, .36)-Z*.004, root.lerp(tip, .77)+Z*.006, tip-Z*.004],
                   [.021, .018, .017, .012], 'Scales', toes, 8)
        skin.sweep([tip-direction*.011, tip+direction*.015, tip+direction*.043-Z*.017],
                   [.012, .011, .0015], 'Fang', toes, 7)


def shield(skin, start, length, axis, half_arc, crest, weight=None, sweep=0.):
    """A cupped, recurved scute. Wrap the lip around a recessed underside.

    The keel trails the scalloped sides; each new row nests under the one
    before it. Map the full width of the glass tile across the outer face.
    """
    arc = [(-1, .02), (-.96, .35), (-.71, .57), (-.29, .74), (-.11, .87),
           (0, 1), (.11, .87), (.29, .74), (.71, .57), (.96, .35), (1, .02),
           (.92, -.24), (.49, -.35), (0, -.4), (-.49, -.35), (-.92, -.24)]
    rows = []
    for t, breadth, bulge, flare in [(0, .43, .16, -.11), (.11, .81, .4, -.05),
                                     (.29, 1, .6, 0), (.62, .96, .78, .07),
                                     (.82, .75, .9, .21), (.955, .44, .75, .47), (1, .16, .45, .61)]:
        row = []
        for x, z in arc:
            y = start-length*(t-.14*abs(x)**1.7*(2*t-1))
            angle = axis+half_arc*x*breadth+sweep*t
            row.append(surface(y, angle, crest*(z*bulge+flare)))
        rows.append(row)
    skin.loft(rows, 'Glass', weight or (lambda p, j: axial(p.y)),
              us=[.5+x*.5 for x, _ in arc]+[0.])


def armour(skin):
    # Broad nuchal collar, narrow waist, heavy hip shields, then a diminishing
    # stack of tail rattles. Gaps between the three files show incandescent skin.
    stations = [.565, .414, .272, .134, -.002, -.147, -.29, -.43, -.57,
                -.706, -.837, -.963, -1.081, -1.188, -1.285, -1.373, -1.448]
    for j, (a, b) in enumerate(zip(stations, stations[1:])):
        step = a-b
        w = section(a)[0]
        tail = j >= 8
        crest = min(.09, .42*w)
        shield(skin, a, step*1.37, 0, .66 if tail else .55, crest)
        for _, s in SIDES:
            shield(skin, a-step*.16, step*1.23, s*(1.16 if tail else 1),
                   .52 if tail else .49, crest*.70, sweep=.1*s)
            if j < 8:
                shield(skin, a-step*.42, step*1.13, s*1.83, .38, crest*.42, sweep=-.07*s)
    shield(skin, -1.42, .139, 0, 1.6, .021)
    # Split casque continues into the neck; side flanges behind the eyes.
    shield(skin, .864, .207, 0, .34, .026, 'head')
    shield(skin, .752, .203, 0, .544, .061, 'head')
    for _, s in SIDES:
        shield(skin, .685, .176, s*1.19, .59, .058, 'head', -.26*s)
        shield(skin, .717, .184, s*1.86, .27, .041, 'head', -.17*s)


def lens(skin, center, width, height, normal, mat):
    # A lenticular eye, not a sphere: narrow tips and a rounded cornea.
    rows = []
    for a in (-1.46, -.99, -.49, 0, .49, .99, 1.46):
        rows.append([center+width*sin(a)+cos(a)*(height*cos(i*tau/14)+normal*sin(i*tau/14))
                     for i in range(14)])
    skin.loft(rows, mat, 'head')


def face(skin):
    for _, s in SIDES:
        # Forward- and upward-facing orbits, raked overhanging brows and
        # black slit pupils. The brow hooks back into the cheek shield.
        eye = V((s*.174, .755, .513))
        normal = V((s*.75, .52, .41)).normalized()
        width = V((s*.61, -.75, .25)).normalized()
        height = (s*width.cross(normal)).normalized()
        lens(skin, eye, width*.091, height*.059, normal*.046, 'Void')
        lens(skin, eye+normal*.021, width*.072, height*.043, normal*.04, 'Eye')
        lens(skin, eye+normal*.049, width*.012, height*.034, normal*.015, 'Void')
        skin.sweep([(s*.086, .838, .508), (s*.117, .795, .54), (s*.153, .738, .571),
                    (s*.19, .67, .582), (s*.215, .609, .596), (s*.242, .565, .615)],
                   [.013, (.039, .024), (.053, .031), (.059, .041), (.037, .027), .004], 'Glass', 'head', 14)
        lens(skin, V((s*.089, .903, .483)), V((s*.015, -.023, .006)),
             V((s*.009, .006, -.004)), V((s*.003, .004, .009)), 'Void')
        skin.sweep([(s*.113, .876, .475), (s*.154, .814, .454),
                    (s*.211, .73, .445), (s*.226, .675, .449), (s*.25, .597, .478)],
                   [.009, .022, .025, .034, .008], 'Glass', 'head')
    # Shallow U-shaped lower jaw with a dark oral lining and a hot tongue.
    jaw = [(.535, .096, .316, .399), (.588, .17, .292, .416), (.68, .208, .292, .391),
           (.746, .188, .296, .38), (.824, .154, .309, .378), (.903, .111, .33, .382),
           (.944, .054, .353, .381), (.95, .014, .363, .374)]
    rows = []
    for y, w, bottom, top in jaw:
        rows.append([V((w*sin(tau*i/24), y, top-(top-bottom)*(.5-.5*cos(tau*i/24))**1.67))
                     for i in range(24)])
    skin.loft(rows, 'Scales', 'jaw')
    skin.sweep([(0, .574, .375), (0, .65, .389), (0, .733, .394), (0, .82, .396),
                (0, .905, .402), (0, .932, .412)],
               [(.103, .03), (.19, .025), (.172, .019), (.138, .018), (.091, .015), (.044, .012)], 'Void', 'head', 20)
    skin.sweep([(0, .568, .39), (0, .65, .393), (0, .742, .381), (0, .82, .378), (0, .918, .375)],
               [(.097, .03), (.175, .024), (.161, .014), (.126, .011), (.058, .009)], 'Void', 'jaw', 20)
    skin.sweep([(0, .563, .399), (0, .691, .398), (0, .78, .389), (0, .875, .387)],
               [(.051, .029), (.096, .022), (.072, .018), (.032, .01)], 'Vents', 'jaw')
    for _, s in SIDES:
        # Submandibular heat stripe; each fang seats in the lip above the
        # opposing tooth row when the jaw clamps down.
        skin.sweep([(s*.155, .575, .338), (s*.2, .662, .329), (s*.181, .744, .335),
                    (s*.147, .817, .343), (s*.096, .911, .355)],
                   [.016, .02, .017, .014, .006], 'Vents', 'jaw')
        for i, (y, x) in enumerate([(.701, .192), (.739, .181), (.773, .168), (.81, .156),
                                    (.846, .144), (.884, .124), (.918, .096), (.938, .057)]):
            fang = i in (2, 5)
            p = V((x*s, y, .416 if i < 6 else .425))
            h = .083 if fang else .057
            r = .017 if fang else .012
            skin.sweep([p, p-Z*.025, p-Z*(h*.72)-Y*.005, p-Z*h-Y*.015],
                       [r, r*.94, r*.52, .001], 'Fang', 'head', 8, Y)
            if i < 6:
                p = V(((x-.024)*s, y+.015, .367))
                skin.sweep([p, p+Z*.021, p+Z*.041-Y*.008], [.013, .01, .001], 'Fang', 'jaw', 7, Y)


def stride(clip, phase, side, front):
    """Diagonal scuttle, with a travelling lateral couple at walking speed."""
    offset = (0. if (side == 'l') != front else .5)
    if front and clip == 'walk':
        offset -= .16
    duty = DUTY[clip]
    p = (phase-offset) % 1
    # Position and velocity both match across each support transition.
    swing = max(0., (p-duty)/(1-duty))
    lift = sin(pi*swing)**2
    travel = STRIDE[clip]*(duty*.5-p+swing*swing*(3-2*swing))
    return travel, lift, sin(tau*swing)*lift


def pose(clip, t):
    phase = t/CLIPS[clip]['duration']
    theta = tau*phase
    moving = clip in STRIDE
    speed = 1 if clip == 'run' else .68
    # Euler inputs below are absolute deviations from the armature rest pose.
    sway = breath = recoil = pull = launch = death = 0.
    forward = drop = roll = gape = pitch = turn = bend = 0.
    if moving:
        sway = speed*sin(theta+.56)
        bend = speed*cos(theta-.95)
        drop = -.022*speed-.017*speed*cos(2*theta-2.25)
        pitch = 3*speed*sin(2*theta-.75)
        turn = -4*sway
        gape = 6+4*cos(2*theta)
        roll = 5*sway
    elif clip == 'idle':
        breath = sin(theta)
        drop = .009*breath
        pitch = 2.8*sin(theta-.5)
        turn = 6*sin(theta+.3)+2*sin(2*theta)
        gape = 2.2+1.9*sin(theta-1.4)
        bend = .14*sin(theta+.5)
    elif clip == 'attack':
        pull = forest.keyed(t, [(0, 0), (.205, 1), (.32, 0)])
        launch = forest.keyed(t, [(.207, 0), (.36, 1), (.44, .91), (.79, 0)])
        forward = -.109*pull+.202*launch
        drop = -.056*pull-.023*launch
        pitch = forest.keyed(t, [(0, 0), (.14, -5), (.26, 22), (.36, -1), (.425, -7), (.62, 4), (.96, 0)])
        gape = forest.keyed(t, [(0, 0), (.13, 9), (.24, 49), (.29, 46), (.35, -2),
                                (.41, -2), (.57, 13), (.84, 0)])
        turn = -8*pull+forest.keyed(t, [(.42, 0), (.54, 9), (.71, -4), (.96, 0)])
        bend = -.56*pull+.25*launch
    elif clip == 'hit':
        recoil = forest.keyed(t, [(0, 0), (.092, 1), (.29, -.16), (.4, 0)])
        forward = -.124*recoil
        pitch, turn, roll = 19*recoil, -24*recoil, 12*recoil
        gape, bend = 22*recoil, -.95*recoil
    else:
        recoil = forest.keyed(t, [(0, 0), (.16, 1), (.41, 0)])
        death = forest.smoothstep(.145, .58, t)
        forward, drop = -.087*recoil, .041*recoil-.112*death
        pitch, roll = 16*recoil-7*death, 9*recoil+22*death
        turn, bend = 17*recoil-26*death, .95*death
        gape = 29*recoil+14*death
    return dict(clip=clip, phase=phase, sway=sway, turn=turn, pitch=pitch, gape=gape,
                bend=bend, roll=roll, death=death, recoil=recoil, launch=launch, pull=pull,
                breath=breath, pelvis_offset=V((.034*sway+.069*death, forward, drop)))


def apply_pose(mob, values, fold_legs):
    rig = forest.RIG
    clip, phase = values['clip'], values['phase']
    theta = tau*phase
    bend, sway, death = values['bend'], values['sway'], values['death']
    pitch, turn, roll = values['pitch'], values['turn'], values['roll']
    moving = clip in STRIDE
    forest.set_pelvis_offset(rig, values['pelvis_offset'])
    rotations, pivots = {'root': Quaternion()}, {}

    def joint(name, rot):
        parent = forest.PARENTS[name][0]
        rotations[name] = rot
        if name == 'pelvis':
            pivots[name] = forest.JOINTS[name][0]+values['pelvis_offset']
        else:
            pivots[name] = pivots[parent]+rotations[parent] @ (forest.JOINTS[name][0]-forest.JOINTS[parent][0])
        forest.set_world_rotation(rig.pose.bones[name], rotations[parent].inverted() @ rot)

    def rotate(name, p=0., y=0., r=0.):
        joint(name, forest.world_quaternion(radians(p), radians(y), radians(r)))

    rotate('pelvis', 0, 11*bend, -roll*.56)
    rotate('spine_01', 1.4*values['breath'], 6*bend, -.17*roll)
    rotate('spine_02', .9*values['breath'], -5*bend, .36*roll)
    rotate('chest', .25*pitch, -12*bend, roll)
    rotate('neck_01', .37*pitch+3*values['launch'], .36*turn-5*bend, .82*roll)
    rotate('head', pitch, turn, .83*roll)
    joint('jaw', rotations['head'] @ Quaternion(X, radians(-values['gape'])))
    for i in range(len(TAIL)-1):
        u = i/(len(TAIL)-2)
        if moving:
            wave = (13+18*u)*cos(theta-.88-u*4.9)
            rise = (2+3*u)*sin(theta-u*5.3)
        else:
            wave = (6+18*u)*sin(theta-u*3.2) if clip == 'idle' else 0.
            wave += 15*bend+u*(42*values['pull']-27*values['launch']+24*values['recoil'])
            wave += death*(77*u+16)
            rise = 3*u*sin(theta-u*4) if clip == 'idle' else 0.
            # The root falls further than the distal tail's sole clearance.
            # Let the first four joints absorb the difference, tip trailing.
            rise += -5.1*(1-forest.smoothstep(.28, .8, u))*death-3*values['pull']-8*u*values['launch']
        rotate(f'tail_{i+1:02}', rise, wave, -.54*roll*(1-u))

    for side, s in SIDES:
        for front in (True, False):
            tag = ('front_' if front else 'hind_')+side
            hip, joint_rest, wrist = limb(s, front)
            parent = 'chest' if front else 'pelvis'
            pivot = pivots[parent]+rotations[parent] @ (hip-forest.JOINTS[parent][0])
            target = wrist.copy()
            lift = flex = 0.
            if moving:
                travel, lift, flex = stride(clip, phase, side, front)
                target += V((s*lift*.053, travel, lift*(.104 if clip == 'run' else .072)))
            target += V((s*.132, .104 if front else -.177, 0))*death
            # Two fixed-length links, with the elbow pole behind the shoulder
            # and the stifle forward. No armature or bone scaling.
            u, v = joint_rest-hip, wrist-joint_rest
            direction = (target-pivot).normalized()
            distance = (target-pivot).length
            pole = V((.57*s, -1 if front else 1, .16))
            pole = (pole-direction*pole.dot(direction)).normalized()
            length = .5*(distance+(u.length_squared-v.length_squared)/distance)
            elbow = pivot+direction*length+pole*sqrt(max(0, u.length_squared-length*length))
            joint('upper_'+tag, u.rotation_difference(elbow-pivot))
            joint('lower_'+tag, v.rotation_difference(target-elbow))
            rotate('paw_'+tag, -13*flex, -s*(8*lift+19*death), s*5*lift)
            rotate('toes_'+tag, 10*lift-20*flex, -s*(12*lift+22*death), s*7*lift)


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    forest.reset_scene()
    forest.FPS = bpy.context.scene.render.fps = FPS
    forest.RIG = skeleton()
    skin = Skin()
    anatomy(skin)
    armour(skin)
    face(skin)
    forest.MESH = skin.finish()
    forest.skin_to_rig(forest.MESH, forest.RIG)
    # Reuse the existing scene, key sampler, NLA export and measurements with
    # this quadruped's own joint hierarchy and absolute pose solve.
    spec = dict(display='Magma Salamander', clips=CLIPS, stride=STRIDE, duty=DUTY)
    forest.styles = SimpleNamespace(MOBS={MOB: spec}, clip_name=lambda mob, k: PREFIX+'_'+k.capitalize())
    forest.apply_pose = apply_pose
    forest.RIG.animation_data_create()
    actions = [forest.bake_clip(MOB, k, lambda t, clip=k: pose(clip, t), ground=k == 'death') for k in CLIPS]
    forest.setup_nla_and_export(actions, OUTPUT)
    meta = forest.write_metadata(MOB, OUTPUT)
    doc, raw = forest.glb_document(OUTPUT)
    verts = sum(doc['accessors'][p['attributes']['POSITION']]['count'] for p in doc['meshes'][0]['primitives'])
    meta.update(skeleton=forest.RIG.name+'/Skeleton3D', mesh_vertices=verts,
                head_radius=.215, head_half=.105, aim=.35,
                source='Original Ironwood procedural mesh, PBR fields, rig and motion; no external inputs.',
                license='CC BY-NC-SA 4.0', blender=bpy.app.version_string,
                sha256=hashlib.sha256(raw).hexdigest(),
                reproducer='blender -b --python-exit-code 1 -P tools/prepare_magma_salamander.py')
    OUTPUT.with_suffix('.json').write_text(json.dumps(meta, indent=2)+'\n', encoding='utf-8')
    print(PREFIX, meta['rest_bounds_min'], meta['rest_bounds_max'], meta['mesh_triangles'], meta['animations'])


if __name__ == '__main__':
    main()
