"""Blender metalwork for the gate seals. Draw in a 100-unit square about (0, 0),
right, up, depth towards the viewer. The exporter sets the final metre scale.
Each piece is a closed casting; silver, gilt, blued steel and crystal share a UV atlas.
"""
from math import cos, sin, tau

import bmesh
from mathutils import Vector

SILVER, GOLD, STEEL, GEM = range(4)


def ellipse(x, y, rx, ry, n=24, phase=0):
    return [(x + rx * cos(phase + i * tau / n), y + ry * sin(phase + i * tau / n)) for i in range(n)]


class Seal:
    def __init__(self):
        self.bm = bmesh.new()

    def face(self, verts, metal):
        self.bm.faces.new(verts).material_index = metal

    def _bridge(self, a, b, metal):
        for j in range(len(a)):
            self.face((a[j-1], a[j], b[j], b[j-1]), metal)

    def loft(self, rings, metal, bands=None):
        """Closed solid from corresponding rings of XYZ points. Caps use metal;
        bands, if given, lists a metal per connecting strip, back to front.
        """
        prev = None
        for i, ring in enumerate(rings):
            row = [self.bm.verts.new(p) for p in ring]
            if prev is None:
                self.face(row[::-1], metal)
            else:
                self._bridge(prev, row, metal if bands is None else bands[i-1])
            prev = row
        self.face(prev, metal)

    def plate(self, outline, metal, back, front, bevel=1.0, edge=None):
        """A die-cut, rolled edge. Simple XY outline; either winding, no closing point."""
        # Bevel one solid in isolation: BMesh reuses deleted vertex slots, and
        # a later plate must never pick up the corners of an earlier casting.
        die = Seal()
        die.loft([[(x, y, d) for x, y in outline] for d in (back, front)], metal)
        bm = die.bm
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.normal_update()
        if bevel:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, profile=.5,
                            affect='EDGES', clamp_overlap=True, material=metal if edge is None else edge)
        verts = {v: self.bm.verts.new(v.co) for v in bm.verts}
        for f in bm.faces:
            self.face([verts[v] for v in f.verts], f.material_index)
        bm.free()

    def cut(self, outline, metal, back, front, peak, edge=GOLD):
        """Raised facets meeting at one XYZ peak inside a star-convex XY outline."""
        base = [self.bm.verts.new((x, y, back)) for x, y in outline]
        lip = [self.bm.verts.new((x, y, front)) for x, y in outline]
        self.face(base[::-1], edge)
        self._bridge(base, lip, edge)
        tip = self.bm.verts.new(peak)
        for i in range(len(lip)):
            self.face((lip[i-1], lip[i], tip), metal)

    def tube(self, path, metal, radius, sides=8, loop=False):
        """Wire or moulding swept through XYZ centres. Radius may vary per point.
        For a closed loop don't repeat the first sample. Keep bends wider than the wire.
        """
        points = [Vector(p) for p in path]
        axis = Vector((0, 0, 1))
        rings = []
        for i, p in enumerate(points):
            before = points[i-1] if i or loop else p
            after = points[(i+1) % len(points)] if i+1 < len(points) or loop else p
            tangent = (after - before).normalized()
            if abs(axis.dot(tangent)) > 0.995:
                axis = tangent.orthogonal().normalized()
            across = tangent.cross(axis).normalized()
            axis = across.cross(tangent)
            r = radius[i] if isinstance(radius, (list, tuple)) else radius
            rings.append([p + r * (axis * cos(tau*j/sides) + across * sin(tau*j/sides)) for j in range(sides)])
        if not loop:
            self.loft(rings, metal)
        else:
            rows = [[self.bm.verts.new(p) for p in ring] for ring in rings]
            for i in range(len(rows)):
                self._bridge(rows[i-1], rows[i], metal)

    def ring(self, x, y, d, r, wire, metal=GOLD, n=36):
        self.tube([(a, b, d) for a, b in ellipse(x, y, r, r, n)], metal, wire, loop=True)

    def jewel(self, x, y, d, rx, ry, metal=GEM, n=8):
        """Cabochon with gold girdle, cut crown and small table. d is the setting's base."""
        h = min(rx, ry)
        rings = [[(a, b, d + z*h) for a, b in ellipse(x, y, rx*k, ry*k, n, angle)]
                 for k, z, angle in ((0.9, 0, 0), (1, 0.18, 0), (0.81, 0.32, 0), (0.43, 0.77, 1.3/n))]
        self.loft(rings, metal, [STEEL, GOLD, metal])
