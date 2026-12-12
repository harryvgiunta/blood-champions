"""The seven treasure seals, in portal_metalwork's right/up/out coordinates."""
from math import cos, radians, sin, tau

from portal_metalwork import Seal, ellipse, GOLD, SILVER, STEEL, GEM


def _pose(s, start, degrees, x=0, y=0, z=0, depth=1):
    """Place one complete motif (including its settings) in the composition."""
    c, t = cos(radians(degrees)), sin(radians(degrees))
    s.bm.verts.ensure_lookup_table()
    for i in range(start, len(s.bm.verts)):
        v = s.bm.verts[i]
        a, b, d = v.co
        v.co = x + c*a - t*b, y + t*a + c*b, z + depth*d


def _cameo(s, yaw, pitch, depth, offset):
    """Show the top and right of a solid, then compress it into the seal's relief."""
    c, t = cos(radians(yaw)), sin(radians(yaw))
    u, v = cos(radians(pitch)), sin(radians(pitch))
    for vert in s.bm.verts:
        x, y, z = vert.co
        x, z = c*x + t*z, c*z - t*x
        vert.co = x, u*y - v*z, offset + depth*(u*z + v*y)


def _diamond(x, y, w, h):
    return [(x, y+h), (x+w, y), (x, y-h), (x-w, y)]


def _octagon(w, h, corner):
    a, b = w - corner, h - corner
    return [(-a, -h), (a, -h), (w, -b), (w, b), (a, h), (-a, h), (-w, b), (-w, -b)]


def _turn(s, profile, bands, n=12, aspect=1):
    # Axial sections of turned metal: height, radius in the picture plane.
    s.loft([[(x, y, z) for x, z in ellipse(0, 0, r, aspect*r, n)] for y, r in profile],
           bands[0], bands)


def _stitch(s, a, b, metal):
    for i in range(len(a)):
        s.face((a[i-1], a[i], b[i], b[i-1]), metal)


def _weapons(s: Seal):
    for side in (-1, 1):
        start = len(s.bm.verts)
        # A folded silver ribbon with a high spine and two long glancing planes.
        blade = []
        for y, w, h in [(-34, 7, 3), (-22, 10, 3.8), (-15, 8.6, 3.6),
                        (45, 7, 3), (53, 5.7, 2.4), (67, .45, .4)]:
            blade.append([(w*x, y, h*z) for x, z in
                          [(-1, 0), (-.66, .65), (0, 1), (.66, .65), (1, 0), (0, -.75)]])
        s.loft(blade, SILVER)
        s.cut([(0, -27), (3.1, -19), (0, 44), (-3.1, -19)], STEEL, 1, 3.6, (0, -14, 4.4))
        s.cut(_diamond(0, -13, 1.8, 9), GOLD, 3, 4.4, (0, -13, 5.2))
        _turn(s, [(-60, 4.7), (-56, 5.3), (-54, 4), (-43, 4.4), (-40, 5.8), (-34, 5)],
              [GOLD, SILVER, STEEL, GOLD, GOLD])
        for y in (-52, -48, -44):
            _turn(s, [(y-1.3, 4), (y, 5), (y+1.3, 4)], [GOLD, GOLD], 10)
        s.plate(_diamond(0, -60, 7.6, 7), SILVER, -4, 4.2, 1.6, GOLD)
        s.jewel(0, -60, 3.8, 4.2, 4.2)
        wing = [(0, -30), (9, -31), (17, -29), (23, -24), (22, -34),
                (16, -38), (8, -39), (0, -43)]
        s.plate(wing + [(-x, y) for x, y in wing[-2:0:-1]], GOLD, -4, 4.6, 1.5)
        for sign in (-1, 1):
            crest = [(sign*x, y) for x, y in [(5, -34), (16, -31), (21, -28),
                                               (19, -34), (14, -36), (6, -37)]]
            s.cut(crest, SILVER, 3, 4.8, (sign*14, -33, 7))
        s.cut(_diamond(0, -35, 10, 11), GOLD, 3.4, 5.3, (0, -35, 7.5))
        s.jewel(0, -35, 6, 6.4, 7.6)
        _pose(s, start, 44*side, z=4.5*side + 1)


def _damage(s: Seal):
    # Sculpt one half of the facial vault. Missing stations are intentional:
    # the orbital and nasal rims continue *into* bowls within this same skin.
    half = [
        [(0,49,0), (10,48,0), (20,45,0), (29,40,0), (36,33,0), (40,25,0), (42,16,0)],
        [(0,43,7), (9,42,7), (18,39,7), (26,35,6), (32,29,6), (37,22,5), (42,9,0)],
        [(0,30,12), (8,30,12), (15,29,12), (24,26,11), (31,22,9), (37,15,6), (41,2,0)],
        [(0,15,14), (6,13,14), (14,16,14), (25,18,11), (32,15,10), (37,10,7), (38,-5,0)],
        [(0,7,15), (5,5,16), (13,8,16), (24,12,14), (31,11,12), (35,7,9), (41,-11,0)],
        [(0,1,14), (4,0,14), None, None, None, (35,-3,8), (42,-16,0)],
        [(0,-5,15), (6,-9,13), None, None, None, (32,-11,10), (39,-22,0)],
        [None, (9,-15,14), (15,-17,13), (22,-17,14), (28,-16,13), (33,-14,11), (34,-25,0)],
        [None, (10,-22,14), (13,-21,13), (18,-23,11), (23,-23,9), (27,-21,7), (27,-27,0)],
        [(0,-25,14), (8,-26,14), (13,-26,13), (17,-27,11), (21,-28,9), (24,-29,6), (23,-31,0)],
        [(0,-34,12), (6,-34,12), (11,-34,11), (15,-34,10), (18,-33,8), (21,-33,5), (22,-33,0)],
    ]
    grid = {}
    for row, points in enumerate(half):
        for col, point in enumerate(points):
            if point is not None:
                x, y, z = point
                grid[row, col] = s.bm.verts.new(point)
                if col:
                    grid[row, -col] = s.bm.verts.new((-x, y, z))
    for r in range(10):
        for c in range(-6, 6):
            quad = [(r, c), (r, c+1), (r+1, c+1), (r+1, c)]
            if all(k in grid for k in quad):
                s.face([grid[k] for k in quad], SILVER)

    def hollow(boundary, cx, cy):
        lip = [grid[k] for k in boundary]
        previous = lip
        for scale, rise, metal in [(.91, 1, SILVER), (.81, -1, GOLD),
                                   (.67, -5, STEEL), (.36, None, STEEL)]:
            ring = [s.bm.verts.new((cx + scale*(v.co.x-cx), cy + scale*(v.co.y-cy),
                                    v.co.z + rise if rise is not None else 1)) for v in lip]
            _stitch(s, previous, ring, metal)
            previous = ring
        s.face(previous, STEEL)

    for side in (-1, 1):
        orbit = ([(4, c) for c in range(1, 6)] + [(5, 5), (6, 5)] +
                 [(7, c) for c in range(5, 0, -1)] + [(6, 1), (5, 1)])
        hollow([(r, side*c) for r, c in orbit], side*19, -3)
    hollow([(6, 0), (6, 1), (7, 1), (8, 1), (9, 1), (9, 0), (9, -1),
            (8, -1), (7, -1), (6, -1)], 0, -18)

    silhouette = ([(0, c) for c in range(-6, 7)] + [(r, 6) for r in range(1, 10)] +
                  [(10, c) for c in range(6, -7, -1)] + [(r, -6) for r in range(9, 0, -1)])
    rim = [grid[k] for k in silhouette]
    previous = rim
    for scale, d, metal in [(.96, -4, SILVER), (.87, -7, GOLD), (.68, -9, STEEL)]:
        ring = [s.bm.verts.new((v.co.x*scale, v.co.y*scale, d)) for v in rim]
        _stitch(s, previous, ring, metal)
        previous = ring
    s.face(previous, STEEL)

    for side in (-1, 1):
        for x, width, bottom, d in [(4, 3.9, -49, 10), (11.6, 3.4, -48, 9), (18, 2.9, -46, 6)]:
            tooth = [[(side*x + a, y, d+b) for a, b in ellipse(0, 0, width*k, 4.5*k, 8)]
                     for y, k in [(-28, .7), (-35, 1), (bottom+2, .87), (bottom, .6)]]
            s.loft(tooth, SILVER, [SILVER, SILVER, GOLD])
        s.tube([(side*x, y, z) for x, y, z in [(4,24,13), (11,22,13), (19,23,12), (27,27,10)]],
               GOLD, [1.5, 1.2, 1, .45], 6)
    s.cut(_diamond(0, 25, 8, 14), GOLD, 6, 13.9, (0, 25, 16))
    s.jewel(0, 25, 14.5, 4.9, 8)


def _gear(s: Seal):
    # The dark transition below the domed crown remains visible through the T slit.
    _turn(s, [(-35, 26), (-26, 33), (-2, 37), (12, 37), (23, 34), (33, 27),
              (40, 16), (43, 6)], [STEEL, STEEL, STEEL, SILVER, SILVER, SILVER, SILVER], 28, .26)
    for side in (-1, 1):
        # Winged temple plates, with cut-away tails between the feathers.
        wing = [(28, 5), (30, 24), (40, 30), (50, 44), (48, 25), (44, 18),
                (49, 21), (45, 8), (38, -2)]
        s.plate([(side*x, y) for x, y in wing], GOLD, -5, 2.5, 1.4)
        for plume, peak in [([(31, 10), (33, 23), (42, 30), (48, 39), (45, 24)], (39, 24, 6)),
                            ([(34, 6), (46, 18), (43, 9), (38, 2)], (40, 10, 5))]:
            x, y, z = peak
            s.cut([(side*a, b) for a, b in plume], SILVER, 1.8, 3, (side*x, y, z))

        # Each station is a cross section normal to X. Both eye edges sweep
        # around the head; the jaw flares away from the recessed face.
        brow = []
        for x, y, d in [(1,-4,15), (11,-1,14), (24,5,11), (33,9,8), (40,8,5)]:
            brow.append([(side*x, y+a, b) for a, b in
                         [(0, 0), (0, d-2), (2, d), (7, d), (11, d-3), (11, 0)]])
        s.loft(brow, GOLD)
        s.tube([(side*x, y, z) for x, y, z in [(3,2,14.6), (11,4,14), (24,10,11),
                                                 (33,14,8), (38,13,5)]], SILVER, 1.9)
        jaw = []
        for x, top, bottom, d in [(9,-16,-46,13), (13,-14,-45,14), (23,-10,-40,12),
                                  (32,-5,-33,9), (34,8,-30,8), (39,7,-26,4)]:
            jaw.append([(side*x, y, z) for y, z in [(top, 0), (top, d-2), (top-3, d),
                        (bottom+5, d-1), (bottom+2, d), (bottom, d-2), (bottom, 0)]])
        s.loft(jaw, SILVER)
        s.tube([(side*x, y, z) for x, y, z in [(10,-43,13), (15,-42,13.5), (23,-37,12),
                                                 (32,-30,9), (38,-25,5)]], GOLD, 1.5)
        for x, y, d in [(16,-27,13.5), (22,-24,12.2), (28,-21,10.5)]:
            s.tube([(side*(x-1), y-7, d-.4), (side*x, y, d), (side*(x+1), y+7, d)],
                   STEEL, [.8, 1.9, 1.3], 6)
        s.jewel(side*35, 7, 6, 5, 5, SILVER)

    keel = []
    for y, w, d in [(-47, 1, 12), (-38, 6, 16), (-5, 7, 17), (5, 12, 18),
                    (19, 8, 15), (39, 6, 10), (50, 1, 5)]:
        keel.append([(-w, y, 0), (-w, y, d-4), (-.68*w, y, d-2), (0, y, d),
                     (.68*w, y, d-2), (w, y, d-4), (w, y, 0)])
    s.loft(keel, GOLD)
    s.cut(_diamond(0, -20, 4.7, 20), SILVER, 10, 16, (0, -7, 18))
    s.jewel(0, 8, 15.8, 7.7, 10)


def _key(s: Seal):
    # Pierced quatrefoil bow. The circular shoulder changes into a square
    # aperture, so the negative space reads as a lozenge after rotation.
    rings = []
    for radius, scallop, square, depth in [(14,0,1,-4), (23,3,0,-5), (26,4,0,-2),
            (26,4,0,3), (24,3,0,6), (22,2,0,6), (19,1,.3,8), (16,0,.8,6),
            (14,0,1,6), (12,0,1,4), (12,0,1,-2)]:
        ring = []
        for i in range(32):
            a = tau*i/32
            x, y = cos(a), sin(a)
            r = (radius + scallop*cos(4*a)) / max(abs(x), abs(y))**square
            ring.append(s.bm.verts.new((x*r, 31+y*r, depth)))
        rings.append(ring)
    for i, metal in enumerate([GOLD, STEEL, GOLD, SILVER, GOLD, STEEL, SILVER, SILVER, GOLD, GOLD, STEEL]):
        _stitch(s, rings[i-1], rings[i], metal)
    for x, y in [(-21,31), (21,31), (0,52), (0,10)]:
        s.cut(_diamond(x, y, 7, 7), GOLD, 4, 8, (x, y, 10))
        s.jewel(x, y, 8.4, 4.8, 4.8)

    _turn(s, [(-63, 3), (-60, 7), (-56, 7), (-54, 6), (-33, 6), (-30, 7.8),
              (-27, 7.8), (-25, 6), (-10, 6), (-8, 9), (-4, 10), (-1, 8), (6, 11), (11, 7)],
          [GOLD, SILVER, GOLD, SILVER, GOLD, GOLD, STEEL, SILVER, GOLD, SILVER, STEEL, GOLD, SILVER], 16)
    bit = [(2,-58), (25,-58), (25,-50), (19,-50), (19,-44), (26,-44), (26,-35),
           (15,-35), (15,-40), (10,-40), (10,-35), (2,-35)]
    s.plate(bit, SILVER, -4.5, 4.5, 1.6, GOLD)
    s.cut(_diamond(12, -49, 4, 7), GOLD, 3, 5, (12, -49, 7))
    s.jewel(12, -49, 5.8, 2.8, 3.6)
    _pose(s, 0, -42, y=3)


def _hoard(s: Seal):
    # Chamfered coffer, tiered foot, shadow joint and overhanging lip.
    body = [(-34,43,19), (-32,46,21), (-28,46,21), (-26,43,18), (-14,43,18),
            (-13,42,17), (-12,43,18), (-1,43,18), (0,46,21), (3,46,21), (4,44,19)]
    s.loft([[(x, y, z) for x, z in _octagon(w, d, 3)] for y, w, d in body],
           STEEL, [GOLD, SILVER, GOLD, SILVER, STEEL, STEEL, SILVER, GOLD, GOLD, STEEL])

    def vault(left, right, radius, metal):
        # Each stave runs along X. End faces are real semicircles in YZ.
        arc = [(6 + radius*sin(i*tau/28)*1.28, radius*cos(i*tau/28)) for i in range(15)]
        base = 3.5 + .3*(radius - 19)
        s.loft([[(x, base, radius)] + [(x, y, z) for y, z in arc] + [(x, base, -radius)]
                for x in (left, right)], metal)

    vault(-44, 44, 19, SILVER)
    for index in (2, 4, 6, 8, 10, 12):
        a = index*tau/28
        s.tube([(x, 6 + 24.32*sin(a), 19*cos(a)) for x in (-43, 43)], STEEL, .75, 6)
    for side in (-1, 1):
        for x, width, radius, metal in [(30,6,21,GOLD), (30,3.4,22,STEEL), (42,3,20.5,GOLD)]:
            vault(side*x-width, side*x+width, radius, metal)
        # Broad corner straps and the three heads along each arched band.
        for x, w, d, metal in [(30,6,20.4,GOLD), (30,3.4,21,STEEL), (41,3,19.5,GOLD)]:
            s.loft([[(side*(x+a), -14+b, z) for a, b in _octagon(w-k, 15.5-k, 1.8)]
                    for k, z in [(0, d-5), (0, d-1), (1, d)]], metal)
        for y, z in [(-22,20.5), (-7,20.5), (10,21.5), (22,17)]:
            s.jewel(side*30, y, z, 2.5, 2.5, SILVER)
        s.cut([(side*x, y) for x, y in [(11,-14), (18,-7), (24,-14), (18,-22)]],
              GOLD, 16, 18.5, (side*18, -14, 21))
        # Stepped end bosses break up the exposed side of the barrel.
        for radius, face, metal in [(16,46,STEEL), (13,47,GOLD), (10,48,SILVER)]:
            arc = [(face-40 + radius*sin(i*tau/20)*1.28, radius*cos(i*tau/20)) for i in range(11)]
            s.loft([[(side*x, y, z) for y, z in arc] for x in (face-1.5, face)], metal)
    s.plate([(-46,4), (46,4), (46,8), (-46,8)], GOLD, -20, 21.5, 1.2)
    shield = [(-14,10), (-9,16), (9,16), (14,10), (13,-12), (0,-23), (-13,-12)]
    s.plate(shield, STEEL, 13, 23, 2, GOLD)
    s.plate([(x*.84, y*.84) for x, y in shield], GOLD, 22, 25, 1.2, SILVER)
    s.plate([(0,9), (5,5), (5,1), (2,-2), (4,-11), (-4,-11), (-2,-2), (-5,1), (-5,5)],
            STEEL, 24, 26, .7)
    for side in (-1, 1):
        s.jewel(side*17, 6, 20, 4.5, 5.5)
    _cameo(s, -21, 12, .33, 5)


def _cards(s: Seal):
    for side in (-1, 1, 0):
        start = len(s.bm.verts)
        frame = [(20,36,4,-2.8), (21,37,4,-1.8), (21,37,4,1), (20,36,4,2.1),
                 (17,33,5,2.1), (16,32,5,1.3), (15,31,5,1.3), (14,30,5,1.9)]
        s.loft([[(x, y, z) for x, y in _octagon(w, h, k)] for w, h, k, z in frame],
               STEEL, [GOLD, SILVER, GOLD, SILVER, GOLD, STEEL, GOLD])
        for corner in (-1, 1):
            x, y = corner*10, corner*24
            s.cut(_diamond(x, y, 3.4, 5), SILVER, 1, 2.2, (x, y, 3.7))
            path = [(-11, 17), (-11, 22), (-6, 27), (0, 27)]
            s.tube([(corner*a, corner*b, 2) for a, b in path], GOLD, [.5, 1, 1, .5], 6)
        s.cut(_diamond(0, 0, 14, 25), GOLD, 1.5, 2.4, (0, 0, 4.6))
        s.cut(_diamond(0, 0, 11, 20), SILVER, 2, 3.5, (0, 0, 5.4))
        if side:
            s.cut(_diamond(0, 0, 6, 13), STEEL, 3, 4.5, (0, 0, 6))
        else:
            star = [(0,17), (4,5), (13,0), (4,-5), (0,-17), (-4,-5), (-13,0), (-4,5)]
            s.cut(star, GOLD, 3, 5, (0, 0, 7))
            s.jewel(0, 0, 5.6, 6.3, 10)
        if side:
            _pose(s, start, -side*32, side*20, -5, -4.5 + side*4.1, .81)
        else:
            _pose(s, start, 0, y=6, z=8)


def _die_face(s, count):
    # A single continuous face with sunken pips. Each square cell shares its
    # perimeter with its neighbours, even where a well replaces its centre.
    start = len(s.bm.verts)
    grid = {}
    for i in range(-3, 4):
        for j in range(-3, 4):
            if i % 2 or j % 2:
                step = 7.6 if abs(i) == abs(j) == 3 else 8.5
                grid[i, j] = s.bm.verts.new((step*i, step*j, 32))
    for i in (-2, 0, 2):
        for j in (-2, 0, 2):
            cell = [grid[i+a, j+b] for a, b in [(1,0), (1,1), (0,1), (-1,1),
                                                 (-1,0), (-1,-1), (0,-1), (1,-1)]]
            pip = (i == j == 0 or (count >= 3 and i == j) or (count == 5 and i == -j))
            if not pip:
                # Split the unpierced tiles at the centre to retain edge midpoints.
                centre = s.bm.verts.new((i*8.5, j*8.5, 32))
                for k in range(0, 8, 2):
                    s.face((centre, cell[k], cell[k+1], cell[(k+2) % 8]), SILVER)
                continue
            for radius, d, metal in [(7.4,32,SILVER), (6.4,33,GOLD), (5.7,32,GOLD), (4.7,29,STEEL)]:
                ring = [s.bm.verts.new((x, y, d)) for x, y in ellipse(i*8.5, j*8.5, radius, radius, 8)]
                _stitch(s, cell, ring, metal)
                cell = ring
            s.face(cell, STEEL)
    border = ([(i,-3) for i in range(-3, 3)] + [(3,j) for j in range(-3, 3)] +
              [(i,3) for i in range(3, -3, -1)] + [(-3,j) for j in range(3, -3, -1)])
    top = [grid[k] for k in border]
    previous = top
    for scale, d, metal in [(1.04,31,GOLD), (1.04,30,STEEL), (1,28,STEEL)]:
        ring = [s.bm.verts.new((v.co.x*scale, v.co.y*scale, d)) for v in top]
        _stitch(s, previous, ring, metal)
        previous = ring
    centre = s.bm.verts.new((0, 0, 28))
    for i in range(len(previous)):
        s.face((centre, previous[i-1], previous[i]), STEEL)
    if count == 1:
        for i in range(8):
            ray = len(s.bm.verts)
            s.cut(_diamond(0, 15, 3.5, 7), GOLD, 31, 32.5, (0, 13, 35))
            _pose(s, ray, i*45)
        s.jewel(0, 0, 30, 8.5, 8.5)
    if count != 5:
        s.bm.verts.ensure_lookup_table()
        for k in range(start, len(s.bm.verts)):
            v = s.bm.verts[k]
            x, y, z = v.co
            v.co = (z, y, -x) if count == 3 else (x, z, -y)


def _roll(s: Seal):
    s.plate([(-28.5,-28.5), (28.5,-28.5), (28.5,28.5), (-28.5,28.5)], SILVER, -28.5, 28.5, 4.6, GOLD)
    for count in (5, 3, 1):
        _die_face(s, count)
    _cameo(s, -39, 32, .27, 5)


RECIPES = {
    'weapons': _weapons,
    'damage': _damage,
    'gear': _gear,
    'key': _key,
    'hoard': _hoard,
    'cards': _cards,
    'roll': _roll,
}
