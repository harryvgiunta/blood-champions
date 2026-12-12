"""Small indexed, UV-mapped surface builder for the armory. Coordinates are glTF metres."""
from math import ceil, pi, tau

import numpy as np

from weapon_paint import FIELDS


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True).clip(1.e-12)


def travel(points):
    distance = np.linalg.norm(np.diff(points, axis=0), axis=-1)
    return np.r_[0., np.cumsum(distance)] / max(distance.sum(), 1.e-12)


class Surface:
    def __init__(self):
        self.vertices = {}
        self.indices = []

    def add(self, mat, points, normals, uv, triangles):
        field, tint = (mat, 1.) if isinstance(mat, str) else mat
        # 16px of dilated colour inside each 512px tile. A few extra texels
        # keep the anisotropic footprint inside the border on steep bevels.
        row, column = divmod(FIELDS.index(field), 4)
        st = (np.asarray(uv).clip(0, 1) * 470 + (21 + 512*column, 21 + 512*row)) / 2048
        data = np.column_stack((points, np.broadcast_to(normals, points.shape), st,
                                np.broadcast_to(tint, points.shape))).astype('<f4')
        indices = [self.vertices.setdefault(tuple(v), len(self.vertices)) for v in data.tolist()]
        self.indices.extend(indices[i] for tri in triangles for i in tri)


class Mesh:
    def __init__(self):
        self.surfaces = {}

    def surface(self, mat):
        field = mat if isinstance(mat, str) else mat[0]
        # Keep the two material densities separate for the thrown balance
        # calculation. A glowing coal is the only other distinct draw.
        key = 'Metal' if field in FIELDS[:4] else 'Ember' if field == 'ember' else 'Organic'
        if key not in self.surfaces:
            self.surfaces[key] = Surface()
        return self.surfaces[key]

    def face(self, mat, points, uv=None):
        p = np.asarray(points, dtype=float)
        relative = p - p[0]
        normal = unit(np.cross(relative[:-1], relative[1:]).sum(axis=0))
        if uv is None:
            u = unit(p[1] - p[0])
            projection = relative @ np.array([u, np.cross(normal, u)]).T
            uv = (projection - projection.min(axis=0)) / np.ptp(projection, axis=0).clip(1.e-12)
        triangles = [(0, i, i+1) for i in range(1, len(p)-1)]
        self.surface(mat).add(mat, p, normal, uv, triangles)

    def loft(self, mat, rings, smooth=True, caps=True):
        p = np.asarray(rings, dtype=float)
        rows, count, _ = p.shape
        centers = p.mean(axis=1)
        spoke = p[0] - centers[0]
        axis = np.cross(spoke, np.roll(spoke, -1, axis=0)).sum(axis=0)
        if axis @ (centers[1]-centers[0]) < 0:
            p = p[:, ::-1]
        if caps:
            self.face(mat, p[0, ::-1])
            self.face(mat, p[-1])
        # The seam duplicates texture coordinates, not normals. Interpolate
        # around a pole by angle, along it by actual distance (not ring index).
        v = travel(centers)
        rim = np.concatenate([p, p[:, :1]], axis=1)
        widths = np.linalg.norm(np.diff(rim, axis=1), axis=2).mean(axis=0)
        u = np.r_[0., np.cumsum(widths)] / widths.sum()
        uv = np.stack(np.meshgrid(u, v), axis=2)
        if not smooth:
            for i in range(rows-1):
                for j in range(count):
                    cycle = ([i, i, i+1, i+1], [j, j+1, j+1, j])
                    self.face(mat, rim[cycle], uv[cycle])
            return
        along = unit(np.diff(p, axis=0))
        across = unit(np.roll(p, -1, axis=1) - p)
        if not caps and np.allclose(p[0], p[-1]):
            tangent = np.concatenate([along[-1:], along]) + np.concatenate([along, along[:1]])
        else:
            tangent = np.concatenate([along[:1], along]) + np.concatenate([along, along[-1:]])
        normals = unit(np.cross(across + np.roll(across, 1, axis=1), tangent))
        normals = np.concatenate([normals, normals[:, :1]], axis=1)
        triangles = []
        for i in range(rows-1):
            for j in range(count):
                a = i*(count+1)+j
                b = a+count+1
                triangles.extend(((a, a+1, b+1), (a, b+1, b)))
        self.surface(mat).add(mat, rim.reshape(-1, 3), normals.reshape(-1, 3),
                              uv.reshape(-1, 2), triangles)

    def tube(self, mat, path, radii, n=12, smooth=True, caps=True, ref=None):
        path = np.asarray(path, dtype=float)
        axes = unit(np.diff(path, axis=0))
        directions = unit(np.r_[axes[:1], axes] + np.r_[axes, axes[-1:]])
        loop = not caps and np.allclose(path[0], path[-1])
        if loop:
            directions[0] = directions[-1] = unit(axes[0] + axes[-1])
        # Parallel-transport the cross section. A fixed world-up frame flips
        # the grain through a vertical tangent on a crook or a curved guard.
        radial = []
        for direction in directions:
            if ref is None or abs(np.dot(direction, ref)) > .99999:
                ref = np.eye(3)[np.argmin(abs(direction))]
            ref = unit(ref - direction * np.dot(direction, ref))
            radial.append(ref)
        radial = np.array(radial)
        if loop:
            radial[-1] = radial[0]
        normal = np.cross(directions, radial)
        angle = tau * np.arange(n) / n
        if np.isscalar(radii):
            radii = [radii] * len(path)
        r = np.array([(a, a) if np.isscalar(a) else a for a in radii])
        x = (r[:, 0, None] * radial)[:, None, :] * np.cos(angle)[None, :, None]
        y = (r[:, 1, None] * normal)[:, None, :] * np.sin(angle)[None, :, None]
        self.loft(mat, path[:, None, :] + x + y, smooth, caps)

    def band(self, mat, z0, z1, r, n=16):
        lip = min(abs(z1-z0)*.23, r*.08)
        a, b = sorted((z0, z1))
        self.tube(mat, [(0, 0, z) for z in (a, a+lip, b-lip, b)], [r-lip, r, r, r-lip], n)

    def wrap(self, mat, z0, z1, r, turns, thickness=.002, n=16):
        t = np.linspace(0, 1, ceil(abs(turns)*n)+1)
        phi = tau*turns*t
        self.tube(mat, np.column_stack([r*np.cos(phi), r*np.sin(phi), z0+(z1-z0)*t]),
                  thickness, n=5, ref=(1, 0, 0))

    def ball(self, mat, center, radii, n=12, steps=7, smooth=True):
        phi = np.linspace(-pi/2+.075, pi/2-.075, steps+1)
        theta = tau*np.arange(n)/n
        rings = np.stack([np.outer(np.cos(phi), np.cos(theta)), np.outer(np.cos(phi), np.sin(theta)),
                          np.outer(np.sin(phi), np.ones(n))], axis=2)
        self.loft(mat, rings*radii + center, smooth)

    def box(self, mat, center, size, bevel=0.):
        x, y, z = np.asarray(size)*.5
        lip = min(bevel, .46*min(x, y, z))
        if lip <= 0.:
            self.loft(mat, np.array([[(x, y, d), (-x, y, d), (-x, -y, d), (x, -y, d)]
                                     for d in (-z, z)]) + center, False)
            return
        rings = []
        for depth, inset in ((-z, .8*lip), (-z+lip, 0.), (z-lip, 0.), (z, .8*lip)):
            a, b = x-inset, y-inset
            rings.append([(a, y-lip, depth), (x-lip, b, depth), (lip-x, b, depth),
                          (-a, y-lip, depth), (-a, lip-y, depth), (lip-x, -b, depth),
                          (x-lip, -b, depth), (a, lip-y, depth)])
        self.loft(mat, np.array(rings) + center, False)
