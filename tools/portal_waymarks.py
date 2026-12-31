"""The nine waygate castings. Local XY is the face of the seal, +Z is relief."""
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


def _chain_link(s, cx, cy, cz, yaw, tilt, rx, ry, wire, metal):
    """One oval iron chain link oriented at yaw in XY and tilted into Z."""
    cyaw, syaw = cos(yaw), sin(yaw)
    ct, st = cos(tilt), sin(tilt)
    pts = []
    for j in range(14):
        a = tau * j / 14
        lx, ly = rx * cos(a), ry * sin(a)
        # Tilt the link around its long axis (local X) so adjacent links interlock
        ty, tz = ly * ct, ly * st
        pts.append((cx + lx * cyaw - ty * syaw, cy + lx * syaw + ty * cyaw, cz + tz))
    s.tube(pts, metal, wire, sides=6, loop=True)


def _chain_along(s, path, step, rx, ry, wire):
    """Place interlocking fouled chain links automatically aligned along a 3D polyline."""
    from math import atan2
    lengths = [0.0]
    for a, b in zip(path, path[1:]):
        lengths.append(lengths[-1] + hypot(b[0] - a[0], b[1] - a[1]))
    total = lengths[-1]
    count = max(2, int(round(total / step)))
    for i in range(count):
        dist = (i + 0.5) * total / count
        seg = 0
        while seg < len(lengths) - 2 and lengths[seg + 1] < dist:
            seg += 1
        span = max(lengths[seg + 1] - lengths[seg], 1e-6)
        f = (dist - lengths[seg]) / span
        a, b = path[seg], path[seg + 1]
        cx = a[0] + (b[0] - a[0]) * f
        cy = a[1] + (b[1] - a[1]) * f
        cz = a[2] + (b[2] - a[2]) * f
        yaw = atan2(b[1] - a[1], b[0] - a[0])
        tilt = 0.72 if i % 2 == 0 else -0.72
        metal = GOLD if i % 3 == 0 else STEEL
        _chain_link(s, cx, cy, cz, yaw, tilt, rx, ry, wire, metal)


def drowned_causeway(s: Seal):
    """Ornate fouled Iron Anchor cradled by curling silver cresting-wave scrolls
    and a central sea-gem jewel."""
    # Top forged anchor shackle ring and crown collar
    s.ring(0, 40, 0, 6.4, 2.2, GOLD, 28)
    _chase(s, _mirror([(0, 36.5), (5.5, 33.5), (5.8, 28.5), (0, 27.5)]),
           -7.0, 2.5, (0, 32, 6.5), STEEL)
    s.jewel(0, 32.5, 5.2, 3.0, 3.0, GOLD, 8)
    # Tapered bevelled iron cross-stock with gilt collar bands and terminal bosses
    _chase(s, _mirror([(0, 28.2), (12, 27.2), (24.5, 25.6), (24.5, 21.0),
                       (12, 20.0), (0, 19.4)]), -6.5, 3.0, (0, 23.8, 7.2), STEEL)
    for side in (-1, 1):
        s.plate([(side * 12.5, 18.8), (side * 16.5, 18.8),
                 (side * 16.5, 28.4), (side * 12.5, 28.4)], GOLD, -6.5, 4.4, 0.8, STEEL)
        s.jewel(side * 25.8, 23.4, -2.5, 4.2, 4.8, GOLD, 10)
        s.jewel(side * 25.8, 23.4, 1.8, 3.2, 3.6, SILVER, 8)
    # Heavy bevelled anchor shank widening cleanly toward the crown
    _chase(s, _mirror([(0, 30.5), (4.5, 27.5), (5.4, 4.0), (7.2, -33.0), (0, -44.5)]),
           -8.2, 3.5, (0, -5, 8.8), STEEL)
    s.cut([(0, 25.5), (2.5, 4.0), (3.8, -32.0), (0, -39.5), (-3.8, -32.0), (-2.5, 4.0)],
          SILVER, 3.0, 6.0, (0, -5, 9.6), GOLD)
    # Sweeping curved iron fluke arms + sharp barbed spearhead palms
    for side in (-1, 1):
        _tusk(s, side, [(2, -38, 6.0), (10, -37, 5.8), (19, -32, 5.4),
                        (27, -23, 4.8), (33, -12, 4.2), (35, -3, 3.2)],
              -1.2, [STEEL, GOLD, STEEL, STEEL, GOLD])
        palm = [(side * x, y) for x, y in ((37, 10.5), (25, -8.5), (34, -4.0), (43, -9.5))]
        if side < 0:
            palm.reverse()
        s.cut(palm, SILVER, -4.0, 3.8, (side * 35.0, -1.5, 8.6), GOLD)
    # Pointed gilt crown spur at bottom nadir
    s.cut([(0, -33.5), (6.2, -39.5), (0, -47.5), (-6.2, -39.5)],
          GOLD, -6.5, 3.2, (0, -40.5, 7.6), STEEL)
    # Fouled coiled anchor chain smoothly interlocking in an S-coil around the shank
    chain_path = [
        (5.5, 37.5, 2.8), (4.8, 31.0, 4.6), (0.0, 25.5, 5.6),
        (-6.2, 20.0, 5.4), (-10.8, 13.0, 4.8), (-11.2, 4.5, 4.2),
        (-7.4, -3.5, 5.0), (-0.5, -10.0, 5.8), (6.8, -15.5, 5.4),
        (12.2, -21.8, 4.5), (13.4, -29.0, 4.0), (8.2, -34.5, 4.2),
    ]
    _chain_along(s, chain_path, step=5.6, rx=4.2, ry=2.45, wire=1.28)
    # Two gracefully curling silver cresting-wave scrolls cradling the anchor
    outer_wave = [
        (13.0, -45.0, 2.5), (22.0, -43.0, 3.5), (31.0, -38.0, 4.4),
        (38.8, -30.5, 5.0), (44.4, -20.5, 5.3), (47.4, -8.5, 5.2),
        (47.4, 4.0, 4.7), (45.2, 15.5, 4.0), (41.2, 24.8, 3.3),
        (36.4, 30.8, 2.6), (31.8, 33.4, 2.0), (28.0, 32.8, 1.5),
        (26.2, 29.8, 1.1), (27.4, 26.8, 0.72),
    ]
    outer_bands = [SILVER, SILVER, SILVER, GOLD, SILVER, SILVER, SILVER,
                   GOLD, SILVER, SILVER, SILVER, SILVER, SILVER]
    inner_spray = [
        (45.6, -9.5, 3.4), (47.4, -1.5, 3.3), (46.6, 6.2, 2.9),
        (43.8, 12.6, 2.4), (39.6, 16.5, 1.85), (35.5, 17.4, 1.3),
        (33.0, 15.2, 0.8),
    ]
    inner_bands = [GOLD, SILVER, SILVER, SILVER, SILVER, SILVER]
    for side in (-1, 1):
        _tusk(s, side, outer_wave, -2.0, outer_bands)
        _tusk(s, side, inner_spray, -0.2, inner_bands)
    # Central sea-gem jewel mounted in an octagonal gilt bezel on the shank
    _chase(s, ellipse(0, 3.0, 11.4, 13.6, 8, tau / 16), 2.2, 6.8, (0, 3.0, 9.6), GOLD)
    s.ring(0, 3.0, 6.4, 9.8, 1.45, GOLD, 24)
    s.jewel(0, 3.0, 6.4, 8.0, 10.2, GEM, 8)
    s.jewel(0, -35.0, 5.2, 3.6, 4.4, GEM, 6)


def pale_gorge(s: Seal):
    """Six-pointed Crystalline Glacier Star & Cleft Ice Spire with silver
    filigree collars and a bright sapphire gem core."""
    # Recessed horizontal frost-lance cross-spurs behind the six-point star
    for side in (-1, 1):
        bar = [(side * x, y) for x, y in ((12, 4.8), (43.5, 0.0), (12, -4.8), (6, 0.0))]
        if side < 0:
            bar.reverse()
        s.cut(bar, SILVER, -6.8, -1.0, (side * 24.0, 0.0, 2.8), STEEL)
    # Four dramatic symmetrical diagonal starburst frost blades (6-fold star wings)
    for angle in (tau / 6, 2 * tau / 6, 4 * tau / 6, 5 * tau / 6):
        kite = ((0, 5.0), (9.2, 16.0), (0, 47.0), (-9.2, 16.0))
        profile = ((.90, -6.8), (1.0, -3.5), (1.0, 0.2), (.82, 2.2), (.42, 5.8), (.08, 7.6))
        s.loft([[(*_bearing(angle, u * k, 16.0 + (r - 16.0) * k), h) for u, r in kite]
                for k, h in profile], GEM, [STEEL, STEEL, GOLD, SILVER, GEM])
        # Twin crystalline chevron frost-barbs branching symmetrically off each blade
        for flank in (-1, 1):
            barb = [_bearing(angle, flank * u, r)
                    for u, r in ((2.6, 17.0), (11.5, 31.5), (4.8, 30.5), (1.8, 22.0))]
            if flank < 0:
                barb.reverse()
            s.cut(barb, SILVER, -5.0, 1.4, (*_bearing(angle, flank * 5.8, 25.5), 5.2), GOLD)
    # Tall faceted hexagonal cleft ice spire piercing the vertical meridian
    _spar(s, (0.0, -47.5, -1.8), (0.0, 41.5), 8.2, 5.8, 0.0, GEM)
    for side in (-1, 1):
        # Twin dramatic cleft upper glacier spires parting into an unmistakable icy fork
        _spar(s, (side * 3.8, -22.0, 1.8), (side * 9.8, 49.0), 7.6, 5.4, side * 0.28, GEM)
        # Lower mirrored twin counter-spires anchoring the vertical star axis
        _spar(s, (side * 3.5, 10.0, 1.2), (side * 7.6, -47.5), 6.5, 4.6, -side * 0.25, SILVER)
    # Silver & gilt hexagonal filigree halo linking all six star blades
    hex_outer = [(*_bearing(i * tau / 6, 0.0, 22.5), 1.6) for i in range(6)]
    s.tube(hex_outer, SILVER, 2.1, sides=6, loop=True)
    hex_inner = [(*_bearing((i + 0.5) * tau / 6, 0.0, 17.2), 3.6) for i in range(6)]
    s.tube(hex_inner, GOLD, 1.4, sides=6, loop=True)
    # Ornate silver filigree chevron collars cinching the cleft spire top & bottom
    for y_sign in (-1, 1):
        collar = _mirror([
            (0.0, y_sign * 18.5), (12.8, y_sign * 21.0),
            (11.0, y_sign * 26.5), (0.0, y_sign * 24.5),
        ])
        if y_sign < 0:
            collar.reverse()
        _chase(s, collar, 2.5, 6.5, (0.0, y_sign * 22.2, 9.2), SILVER)
        s.jewel(0.0, y_sign * 22.2, 7.6, 3.0, 3.4, GOLD, 6)
    # Six small crystal frost-beads at the hexagonal filigree joints
    for i in range(6):
        jx, jy = _bearing(i * tau / 6, 0.0, 22.5)
        s.jewel(jx, jy, 2.6, 2.8, 2.8, GEM, 6)
    # Stepped hexagonal star-bezel & bright sapphire gem core
    s.loft([[(x, y, z) for x, y in ellipse(0, 0, r, r, 6, tau / 12)]
            for r, z in ((12.5, 2.5), (14.2, 5.5), (13.6, 8.2), (11.2, 9.8), (9.6, 9.0))],
           STEEL, [STEEL, GOLD, SILVER, GOLD])
    for i in range(6):
        px, py = _bearing(i * tau / 6, 0.0, 11.6)
        s.cut(ellipse(px, py, 1.7, 1.7, 6), GOLD, 7.5, 10.2, (px, py, 12.2), STEEL)
    s.jewel(0, 0, 8.2, 8.8, 10.8, GEM, 6)


RECIPES = {
    "wilderness": wilderness,
    "caves": caves,
    "arena": arena,
    "market": market,
    "shop": shop,
    "boss": boss,
    "expedition": expedition,
    "drowned_causeway": drowned_causeway,
    "pale_gorge": pale_gorge,
}
