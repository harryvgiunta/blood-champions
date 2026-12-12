"""Pattern cutting for the Ranger. Coordinates here are millimetres, Y up, Z forward.

Lay UVs down along the cut edges before the pieces are bent. In particular a
coat, a sleeve and a coif should all have horizontal rows of the SAME size
rings; a box projection would change direction at every bevel. Full loops
share vertices at the seam, but not UVs. The second coordinate of the trim
map is one selvage to the other, irrespective of the width of the braid.
"""
from collections import defaultdict
from math import cos, sin, pi, tau

import bmesh
import bpy
import numpy as np
from mathutils import Vector


TILE = 320
SIDES = ((1, 'l'), (-1, 'r'))


def lerp(a, b, t):
    return a + (b - a) * t


def smooth(a, b, x):
    t = max(0., min(1., (x - a) / (b - a)))
    return t*t*(3 - 2*t)


def between(a, b, t):
    return {a: 1-t, b: t}


def spine(p):
    y = p.y
    for bottom, top, a, b in [(995, 1110, 'pelvis', 'spine_01'),
                               (1110, 1230, 'spine_01', 'spine_02'),
                               (1230, 1340, 'spine_02', 'spine_03')]:
        if y < top:
            return between(a, b, smooth(bottom, top, y))
    return {'spine_03': 1}


def hood(p):
    if p.y < 1535:
        return between('spine_03', 'neck_01', smooth(1470, 1535, p.y))
    return between('neck_01', 'Head', smooth(1535, 1615, p.y))


def leg(side):
    def weights(p):
        if p.y > 775:
            return between('thigh_' + side, 'pelvis', smooth(775, 995, p.y))
        if p.y < 180:
            return between('foot_' + side, 'calf_' + side, smooth(53, 175, p.y))
        return between('calf_' + side, 'thigh_' + side, smooth(474, 613, p.y))
    return weights


def arm(side):
    def weights(p):
        x = abs(p.x)
        if x < 285:
            return between('clavicle_' + side, 'upperarm_' + side, smooth(120, 266, x))
        if x > 580:
            return between('lowerarm_' + side, 'hand_' + side, smooth(638, 716, x))
        return between('upperarm_' + side, 'lowerarm_' + side, smooth(368, 520, x))
    return weights


def profile(rows, level):
    """Linear interpolation of the remaining measurements by the first."""
    for a, b in zip(rows, rows[1:]):
        if level <= b[0]:
            t = max(0., (level-a[0]) / (b[0]-a[0]))
            return tuple(lerp(i, j, t) for i, j in zip(a[1:], b[1:]))
    return rows[-1][1:]


def roundel(angle, height, width, depth, z=0, x=0):
    return Vector((x + width*sin(angle), height, z + depth*cos(angle)))


def lengths(path):
    result = [0.]
    for a, b in zip(path, path[1:]):
        result.append(result[-1] + (a-b).length)
    return result


class Cut:
    """One skinned object per slot; one draw per distinct material on it."""
    def __init__(self):
        self.points = []
        self.faces = []
        self.uv = []
        self.paint = []
        self.weights = defaultdict(list)

    def vertex(self, point, bind):
        i = len(self.points)
        p = Vector(point)
        self.points.append((p.x*.001, -p.z*.001, p.y*.001))
        if isinstance(bind, str):
            self.weights[bind, 1.].append(i)
        else:
            groups = bind(p) if callable(bind) else bind
            active = [(name, w) for name, w in groups.items() if w > .0001]
            total = sum(w for _, w in active)
            if not 1 <= len(active) <= 4:
                raise ValueError(f'Bad skin at {p}: {groups}')
            for name, weight in active:
                self.weights[name, round(weight/total, 6)].append(i)
        return i

    def face(self, mat, indices, uvs):
        self.faces.append(indices)
        self.paint.append(mat)
        self.uv.extend(uvs)

    def panel(self, mat, bind, rows, *, loop=False, flip=False, repeat=None):
        """Rows proceed from the hem to the top, left to right seen from outside."""
        rows = [[Vector(p) for p in row] for row in rows]
        count = len(rows[0])
        columns = count if loop else count-1
        indices = [[self.vertex(p, bind) for p in row] for row in rows]
        if loop:
            for row, ids in zip(rows, indices):
                row.append(row[0])
                ids.append(ids[0])
        # Distance in the flattest pattern, not angle around an ellipse. Keep
        # vertical threads in register even where the pattern darts inward.
        distances = np.array([lengths(row) for row in rows])
        u = distances.mean(axis=0)
        v = np.mean([lengths(line) for line in zip(*rows)], axis=0)
        if repeat is None:
            repeat = u[-1] / (240 if mat == 'trim' else TILE)
            if loop:
                repeat = max(1, round(repeat))
        u *= repeat / u[-1]
        v /= v[-1] if mat == 'trim' else TILE
        for j in range(len(rows)-1):
            low, high = indices[j:j+2]
            for k in range(columns):
                ids = (low[k], low[k+1], high[k+1], high[k])
                uv = ((u[k], v[j]), (u[k+1], v[j]), (u[k+1], v[j+1]), (u[k], v[j+1]))
                self.face(mat, ids[::-1] if flip else ids, uv[::-1] if flip else uv)

    def sweep(self, mat, bind, levels, sample, n=32, arc=None, **options):
        lo, hi = arc or (-pi, pi)
        angles = [lerp(lo, hi, k/n) for k in range(n + int(arc is not None))]
        self.panel(mat, bind, [[sample(t, h) for t in angles] for h in levels],
                   loop=arc is None, **options)

    def rings(self, mat, bind, rows, **options):
        self.sweep(mat, bind, rows, lambda t, row: roundel(t, *row), **options)

    def cord(self, mat, bind, points, radius, sides=6, closed=False):
        """Parallel-transported section for a welt, cord, rib or rolled rim."""
        path = [Vector(p) for p in points]
        radii = radius if isinstance(radius, (tuple, list)) else [radius] * len(path)
        frame = None
        rows = []
        for j, (p, r) in enumerate(zip(path, radii, strict=True)):
            prev = path[j-1] if j or closed else p
            after = path[(j+1) % len(path)] if j+1 < len(path) or closed else p
            axis = (after-prev).normalized()
            if frame is None:
                frame = axis.orthogonal().normalized()
            else:
                frame = (frame-axis*frame.dot(axis)).normalized()
            cross = axis.cross(frame)
            rows.append([p + r*(cos(tau*i/sides)*frame + sin(tau*i/sides)*cross)
                         for i in range(sides)])
        if closed:
            rows.append(rows[0])
        self.panel(mat, bind, rows, loop=True, repeat=tau*max(radii)/TILE)

    def stud(self, mat, bind, center, normal, radius=6, tall=1., sides=8, depth=None):
        """Peened fastener or faceted stone; its open foot seats in the parent."""
        p, out = Vector(center), Vector(normal).normalized()
        axis = Vector((0, 1, 0)) if abs(out.y) < .95 else Vector((0, 0, -1))
        across = axis.cross(out).normalized()
        up = out.cross(across)
        depth = depth or radius*.72
        rows = []
        for h, scale in [(-.28, .94), (.35, 1), (1, .48)]:
            rows.append([p + out*(h*depth) + radius*scale*(across*cos(tau*i/sides)
                         + up*tall*sin(tau*i/sides)) for i in range(sides)])
        start = len(self.points)
        self.panel(mat, bind, rows, loop=True, repeat=radius*tau/TILE)
        span = radius/TILE
        self.face(mat, tuple(range(start+sides*2, start+sides*3)),
                  [(span*cos(tau*i/sides), span*sin(tau*i/sides)) for i in range(sides)])

    def finish(self, name, rig, materials):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.points, [], self.faces)
        slots = dict.fromkeys(self.paint)
        for index, key in enumerate(slots):
            mesh.materials.append(materials[key])
            slots[key] = index
        mesh.polygons.foreach_set('material_index', np.array([slots[k] for k in self.paint], np.int32))
        mesh.polygons.foreach_set('use_smooth', np.ones(len(self.faces), bool))
        uv = mesh.uv_layers.new(name='UVMap')
        uv.data.foreach_set('uv', np.asarray(self.uv, dtype=np.float32).ravel())
        if mesh.validate(verbose=True):
            raise ValueError(f'Invalid topology: {name}')
        # MikkTSpace accepts tris/quads, not polygonal studs or outsoles.
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        for (bone, weight), ids in self.weights.items():
            if bone not in rig.data.bones:
                raise ValueError(f'{name}: no joint {bone}')
            group = obj.vertex_groups.get(bone) or obj.vertex_groups.new(name=bone)
            group.add(ids, weight, 'REPLACE')
        obj.parent = rig
        obj.modifiers.new('Armature', 'ARMATURE').object = rig
        return obj
