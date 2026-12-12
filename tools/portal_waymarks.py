"""The seven waygate castings. Local XY is the face of the seal, +Z is relief."""
from math import cos, hypot, sin, tau

from portal_metalwork import Seal, ellipse, GOLD, SILVER, STEEL, GEM


def _mirror(half):
    """Right half, starting and ending on the centre line."""
    return half + [(-x, y) for x, y in half[-2:0:-1]]


def _chase(s, outline, back, rim, crest, metal=SILVER):
    """Draw the metal up to a small table, leaving a gilt arris and a dark return.
    The table centre must see every edge of the die (including the bough notches).
    """
    cx, cy, height = crest
    profile = ((.90, back), (1, back + 1.5), (1, rim - 1.4), (.89, rim), (.12, height))
    s.loft([[(cx + (x-cx)*k, cy + (y-cy)*k, z) for x, y in outline]
            for k, z in profile], metal, [STEEL, STEEL, GOLD, metal])


def _tusk(s, side, path, depth, bands):
    """Bent, fluted ivory with collars cast into the sweep. Samples are x, y, radius."""
    rings = []
    for i, (x, y, r) in enumerate(path):
        a, b = path[max(0, i-1)], path[min(len(path)-1, i+1)]
        dx, dy = b[0]-a[0], b[1]-a[1]
        scale = r / hypot(dx, dy)
        rings.append([(side*(x + dy*scale*sin(t)), y - dx*scale*sin(t), depth + r*cos(t))
                      for t in (tau*j/10 for j in range(10))])
    s.loft(rings, SILVER, bands)


def wilderness(s: Seal):
    # The branch tips sweep down, but the return cuts sweep up. Keep daylight
    # between the three skirts at the outside; overlap only across the spine.
    _chase(s, _mirror([(0, -14), (8, -20), (7, -38), (12, -45), (0, -48)]),
           -8, -1, (0, -34, 4))
    s.cut([(0, -28), (4, -40), (0, -45), (-4, -40)], GOLD, -2, 3, (0, -39, 5))
    for width, foot, rim, stone in ((45, -28, -2, 6.5), (36, -7, 3, 5), (26, 14, 8, 4)):
        outline = _mirror([(0, foot+35), (.46*width, foot+15), (width, foot),
                           (.59*width, foot+4), (.66*width, foot-1),
                           (.25*width, foot+2), (0, foot-4)])
        y = foot + 13
        _chase(s, outline, rim-6, rim, (0, y, rim+6))
        # Split the long upper plane into two folded sprays on each side.
        for side in (-1, 1):
            w = width * side
            s.cut([(.06*w, y+6), (.41*w, y+1), (.76*w, foot+3), (.32*w, foot+8)],
                  SILVER, rim-2, rim+1, (.32*w, y-1, rim+5.5))
            s.tube([(.11*w, y+4, rim+5), (.32*w, y-1, rim+5.4),
                    (.54*w, y-5, rim+3)], GOLD, [.35, 1.12, .4], sides=6)
        s.jewel(0, y, rim+5, stone, stone*1.55, GEM if width == 45 else GOLD, 6)


def _spar(s, base, tip, width, depth, twist, crown):
    # Long hexagonal habit; the termination is a separate colour, not a
    # flat triangle. Rotate each section about the growth axis to catch light.
    x, y, z = base
    dx, dy = tip[0]-x, tip[1]-y
    length = hypot(dx, dy)
    section = ellipse(0, 0, width, depth, 6, twist)
    profile = ((0, .52), (.12, .82), (.18, .88), (.23, .84), (.64, 1),
               (.68, 1.025), (.72, .95), (.89, .48), (1, .065))
    s.loft([[(x + dx*t + u*k*dy/length, y + dy*t - u*k*dx/length, z + v*k)
             for u, v in section] for t, k in profile], crown,
           [STEEL, GOLD, STEEL, SILVER, GOLD, GOLD, crown, SILVER])


def caves(s: Seal):
    _spar(s, (-3, -41, 1), (3, 49), 16, 10, .39, GEM)
    _spar(s, (-12, -38, -1), (-44, 18), 12, 7, .17, SILVER)
    _spar(s, (11, -39, -.5), (43, 10), 13, 7, .67, SILVER)
    _spar(s, (-17, -39, 3), (-44, -17), 7, 5, .24, SILVER)
    _spar(s, (15, -39, 3), (45, -21), 7.5, 5, .55, SILVER)
    # A younger pair growing across the roots, in front of the tall prism.
    _spar(s, (-4, -42, 9), (-20, -6), 8, 6, .68, GEM)
    _spar(s, (3, -41, 9.5), (17, 1), 8.5, 6, .29, GEM)
    _chase(s, [(-27, -30), (-11, -33), (0, -26), (14, -35), (24, -32),
               (16, -42), (-2, -48), (-19, -42)], -5, 9, (0, -39, 14), GOLD)
    s.jewel(0, -37, 12, 6, 8, GEM, 8)


def arena(s: Seal):
    # Two tongues of white fire cup the garnet without closing the silhouette.
    for side in (-1, 1):
        _tusk(s, side, [(3, -39, 4), (14, -37, 5), (18, -35, 6), (26, -29, 7),
                        (33, -19, 7.5), (37, -6, 6), (37, 6, 4.5), (33, 22, .65)],
              -1, [SILVER, GOLD, SILVER, SILVER, SILVER, SILVER, SILVER])
        _tusk(s, side, [(35, -15, 4), (42, -7, 4.5), (46, 2, 3), (48, 13, .55)],
              -2, [GOLD, SILVER, SILVER])
    pear = _mirror([(0, 49), (6, 34), (14, 20), (22, 7), (25, -2), (25, -12),
                    (22, -21), (16, -28), (8, -33), (0, -34)])
    # Broad silver bezel, narrow gold claw, high crown and a pear-shaped table.
    profile = ((.85, -8), (1, -4), (1, 1), (.84, 5), (.77, 6), (.51, 13))
    s.loft([[(x*k, (y+8)*k-8, z) for x, y in pear] for k, z in profile], GEM,
           [STEEL, GOLD, SILVER, GOLD, GEM])
    s.tube([(-10, 1, 12), (-10, -7, 13), (-8, -13, 13.2), (-4, -17, 13.2),
            (3, -20, 13)], SILVER, [.55, 2.2, 2.6, 1.9, .45])
    _chase(s, [(0, -27), (10, -37), (0, -48), (-10, -37)], -6, 3, (0, -37, 8))
    s.jewel(0, -37, 7, 4, 5)


def market(s: Seal):
    # Turned foot and spindle. Horizontal sections keep the shaft full in profile.
    profile = ((-45, 19, 8), (-41, 21, 9), (-37, 19, 8), (-34, 12, 6),
               (-28, 6, 5), (-24, 7, 6), (-21, 5, 5), (19, 5.5, 5), (28, 8, 6))
    s.loft([[(x, y, z) for x, z in ellipse(0, 0, w, d, 12)] for y, w, d in profile],
           GOLD, [STEEL, GOLD, SILVER, SILVER, GOLD, GOLD, SILVER, GOLD])
    s.cut([(0, 19), (2.5, 5), (0, -20), (-2.5, 5)], GOLD, 3, 5, (0, 5, 7))
    _chase(s, _mirror([(0, 32), (11, 30), (24, 23), (31, 22), (37, 25),
                       (36, 16), (28, 13), (10, 18), (0, 17)]), -6, 2, (0, 24, 7))
    _chase(s, [(0, 48), (9, 36), (0, 24), (-9, 36)], -5, 3, (0, 36, 8))
    s.jewel(0, 24, 5, 9, 9, GEM, 12)
    for side in (-1, 1):
        x = side*30
        s.jewel(x, 19, 1, 5, 5, GOLD)
        for offset in (-15, 15):
            s.tube([(x, 17, 0), (x+offset, -13, 0)], SILVER, 2.1)
        # Hammered bowls with a projecting rolled rim and a drop at the nadir.
        bowl = ((-28, 3, 3), (-24, 6, 4), (-22, 10, 6), (-18, 15, 8),
                (-14, 17, 9), (-13, 19, 10), (-10, 19, 10), (-9, 17, 9))
        s.loft([[(u, y, z) for u, z in ellipse(x, 0, w, d, 16)] for y, w, d in bowl],
               GOLD, [GOLD, SILVER, SILVER, SILVER, STEEL, GOLD, SILVER])
        s.jewel(x, -15, 8, 3.5, 4.5)


def shop(s: Seal):
    # The five gores flare as the canvas falls away from the ridge pole. A
    # shallow crown on each fold keeps the stripes readable at grazing angles.
    s.tube([(-37, 36, -3), (37, 36, -3)], GOLD, 3)
    for side in (-1, 1):
        x = 34*side
        s.jewel(x, 36, -5, 5, 7, GOLD)
        s.tube([(x, -36, -1), (x, 12, -1)], SILVER, 5.2)
        s.tube([(x, -6, -1), (x, 2, -1)], GOLD, [5.5, 7])
        s.tube([(x, -16, -2), (20*side, 3, -2)], GOLD, 2.6)
    for i in range(-2, 3):
        cloth = SILVER if i % 2 == 0 else STEEL
        rings = []
        for y, pitch, z in ((36, 13, -3), (27, 15, -1), (17, 17, 3), (9, 19, 9)):
            x, w = i*pitch, pitch/2-.25
            rings.append([(x+u, y, z+v) for u, v in
                          ((-w, -4), (w, -4), (w, 1), (.6*w, 2.5), (0, 3), (-.6*w, 2.5), (-w, 1))])
        s.loft(rings, cloth)
        x = 19*i
        scallop = [(x-9.25, 11), (x+9.25, 11)]
        scallop += [(x+9.25*cos(tau*j/16), 6-11*sin(tau*j/16)) for j in range(9)]
        s.plate(scallop, cloth, 5.5, 13, 1.25, GOLD)
        if cloth == STEEL:
            s.jewel(x, 5, 12, 3, 5)
    s.tube([(-47, 10, 11), (47, 10, 11)], GOLD, 1.65)
    # A wide open serving hatch above a coffered oak-and-metal counter.
    s.plate([(-40, -24), (40, -24), (37, -44), (-37, -44)], STEEL, -8, 4, 2, GOLD)
    s.plate([(-44, -21), (44, -21), (42, -29), (-42, -29)], SILVER, -6, 9, 1.6, GOLD)
    for side in (-1, 1):
        s.cut([(side*x, y) for x, y in ((9, -35), (22, -30), (35, -35), (22, -41))],
              SILVER, 2, 5, (side*22, -35, 8))
    s.jewel(0, -34, 3, 9, 11)


def boss(s: Seal):
    for side in (-1, 1):
        _tusk(s, side, [(16, 14, 10), (24, 15, 11), (28, 16, 11.5), (31, 17, 10),
                        (37, 21, 8.5), (42, 29, 6.5), (44, 38, 4), (43, 48, .7)],
              -1, [STEEL, GOLD, STEEL, SILVER, SILVER, SILVER, SILVER])
    skull = _mirror([(0, 33), (13, 30), (24, 23), (30, 11), (29, 1), (26, -8),
                     (29, -17), (24, -24), (15, -26), (12, -31), (0, -33)])
    s.loft([[(x*k, y*k, z) for x, y in skull]
            for k, z in ((.80, -9), (1, -3), (1, 1), (.94, 3), (.81, 7))],
           SILVER, [STEEL, STEEL, GOLD, SILVER])
    for side in (-1, 1):
        # Deep black orbits, overhanging brow and high cheek planes. The eye
        # stones sit low, leaving the downward slash of each socket intact.
        orbit = [(4, -3), (22, 7), (23, -2), (20, -10), (14, -14), (7, -12)]
        s.plate([(side*x, y) for x, y in orbit], STEEL, 3, 8.5, 1)
        s.cut([(side*x, y) for x, y in ((9, -6), (20, 0), (16, -8), (11, -9))],
              GEM, 8, 9, (14*side, -6, 11), STEEL)
        _chase(s, [(side*x, y) for x, y in ((1, -6), (1, 8), (14, 18), (27, 14),
                                            (24, 5), (10, -1))], 2, 9, (12*side, 8, 15))
        s.cut([(side*x, y) for x, y in ((9, -16), (20, -12), (26, -7),
                                        (27, -17), (16, -24))], SILVER, 1, 7.5, (21*side, -17, 12))
        _chase(s, [(side*x, y) for x, y in ((6, -24), (17, -22), (14, -37), (9, -48))],
               -4, 6, (11*side, -31, 11))
        s.cut([(side*x, y) for x, y in ((.8, -25), (6, -26), (4, -39), (1, -37))],
              SILVER, -2, 7.5, (3*side, -30, 10))
    s.plate([(0, -10), (7, -24), (0, -22), (-7, -24)], STEEL, 4, 9, 1)
    _chase(s, [(0, 36), (9, 21), (0, 1), (-9, 21)], 1, 9.5, (0, 21, 14), GOLD)
    s.jewel(0, 21, 12, 4, 8)


def _chapter_ring(s):
    # Revolve a stepped section rather than stacking toruses: one continuous
    # annulus with a sunken blued scale between two polished rails.
    section = ((27, -7), (34, -7), (35, -5), (35, -1), (34, .5),
               (33, -1), (28, -1), (27, .5), (26, -1), (26, -5))
    finish = (STEEL, GOLD, STEEL, GOLD, GOLD, STEEL, GOLD, GOLD, STEEL, GOLD)
    rows = [[s.bm.verts.new((x, y, z)) for x, y in ellipse(0, 0, r, r, 64)]
            for r, z in section]
    for i, metal in enumerate(finish):
        a, b = rows[i], rows[(i+1) % len(rows)]
        for j in range(len(a)):
            s.face((a[j-1], a[j], b[j], b[j-1]), metal)


def _bearing(angle, across, radius):
    return (sin(angle)*radius + cos(angle)*across, cos(angle)*radius - sin(angle)*across)


def expedition(s: Seal):
    _chapter_ring(s)
    for i in range(8):
        angle = i*tau/8
        mid = angle + tau/16
        # Graduations measure from the half-wind. The middle mark is a
        # diamond-shaped index that bridges both rails of the dial.
        for tick in (-2, -1, 1, 2):
            a = mid + tick*tau/64
            inner = 28.5 if abs(tick) == 2 else 30
            corners = [(-.52, inner), (.52, inner), (.52, 33), (-.52, 33)]
            s.loft([[(*_bearing(a, u, r), z) for u, r in corners] for z in (-1.5, .1)], SILVER)
        s.cut([_bearing(mid, u, r) for u, r in ((0, 24), (2.4, 30), (0, 36), (-2.4, 30))],
              GOLD, -3, 1, (*_bearing(mid, 0, 30), 3))
        # The four lesser winds pass under the cardinal points. Both have a
        # silver roof folded along the meridian and a fine, recessed blue quill.
        major = i % 2 == 0
        length, width, shoulder = (50, 11, 12) if major else (40, 7.5, 14)
        z = 3 if major else 0
        kite = ((0, 1), (width, shoulder), (0, length), (-width, shoulder))
        profile = ((.92, -5), (1, -3), (1, 0), (.86, 1.4), (.42, 6), (.32, 5.5), (.06, 9))
        s.loft([[(*_bearing(angle, u*k, shoulder+(r-shoulder)*k), z+h) for u, r in kite]
                for k, h in profile], GOLD, [STEEL, STEEL, GOLD, SILVER, STEEL, GOLD if major else SILVER])
    # A raised octagonal bearing, knurled at the corners, with a north-south
    # marquise. The crown stands proud of even the four upper ridges.
    s.loft([[(x, y, z) for x, y in ellipse(0, 0, r, r, 8, tau/16)]
            for r, z in ((11, 3.5), (13, 7), (13, 10), (11.5, 12), (10, 11))],
           STEEL, [STEEL, STEEL, GOLD, SILVER])
    s.ring(0, 0, 11.5, 9, 1.25, GOLD, 32)
    for i in range(8):
        x, y = _bearing((i+.5)*tau/8, 0, 11.5)
        s.cut(ellipse(x, y, 1.35, 1.35, 6), GOLD, 10, 12, (x, y, 13.5))
    s.jewel(0, 0, 10.5, 6.5, 10.5, GEM, 8)


RECIPES = {
    "wilderness": wilderness,
    "caves": caves,
    "arena": arena,
    "market": market,
    "shop": shop,
    "boss": boss,
    "expedition": expedition,
}
