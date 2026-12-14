"""Talon, guard, roll and thrown-piece reliefs in portal metalwork coordinates."""
from math import cos, pi, radians, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_rewards import blade


def _place(s, first, angle, x=0, y=0, d=0, scale=1):
    """Set a finished piece, turning clockwise from twelve o'clock."""
    a = radians(angle)
    c, t = scale*cos(a), scale*sin(a)
    s.bm.verts.ensure_lookup_table()
    for i in range(first, len(s.bm.verts)):
        v = s.bm.verts[i]
        u, w, h = v.co
        v.co = x + c*u + t*w, y + c*w - t*u, d + scale*h


def _boss(s, x, y, d, outline, metal=SILVER, h=10):
    # The waist, gold shoulder and glancing face of a hammered setting.
    s.loft([[(x + k*u, y + k*v, d + z*h) for u, v in outline]
            for k, z in ((.88, -.55), (1, -.2), (1, .24), (.86, .56), (.57, 1))],
           metal, [STEEL, STEEL, GOLD, metal])


def _spark(s, x, y, d, w, h, metal=GEM):
    s.cut([(x + u*w, y + v*h) for u, v in
           [(0, 1), (.22, .22), (1, 0), (.22, -.22), (0, -1),
            (-.22, -.22), (-1, 0), (-.22, .22)]], metal, d-3, d, (x, y, d+5))


def _arc(s, x, y, d, rx, ry, start, end, width, metal=SILVER, steps=10):
    # A lenticular cutting plane with a fine gilt wire following the high edge.
    path = []
    for i in range(steps+1):
        t = i/steps
        a = radians(start + (end-start)*t)
        w = .55 + width*sin(pi*t)**.85
        path.append((x + rx*cos(a), y + ry*sin(a), d + 2*sin(pi*t), w, .65*w))
    blade(s, path, metal)


def _dagger(s, x, y, d, angle, scale, metal=SILVER):
    """A small leaf blade, swept quillons and a stone set over the tang.
    Set by the guard; the point is 66 units ahead and the pommel 34 behind.
    """
    start = len(s.bm.verts)
    sections = []
    for y0, w, h in [(-3, 7, 3), (11, 12, 6), (24, 10, 5), (53, 4, 2.6), (66, .5, .45)]:
        sections.append([(u*w, y0, v*h) for u, v in
                         [(-1, 0), (-.62, .58), (0, 1), (.62, .58), (1, 0), (0, -.7)]])
    s.loft(sections, metal)
    s.cut([(0, 1), (3, 12), (0, 48), (-3, 12)], GOLD, 1, 3, (0, 11, 7))
    s.loft([[(u, y0, v) for u, v in ellipse(0, 0, r, r, 6)]
            for y0, r in [(-34, 3), (-29, 7), (-23, 4), (-5, 5)]], GOLD, [GOLD, GOLD, STEEL])
    for side in (-1, 1):
        s.cut([(side*u, v) for u, v in [(0, 5), (12, 3), (19, 8), (16, -3), (0, -9)]],
              GOLD, -4, 3, (side*11, 0, 7))
    s.jewel(0, 0, 4, 7, 10, GEM, 4)
    _place(s, start, angle, x, y, d, scale)


def _chevron(s, x, y, d, angle, w, h, metal):
    start = len(s.bm.verts)
    for side in (-1, 1):
        s.cut([(0, h), (side*w, -h), (0, -.14*h)], metal, -3, 1, (side*.32*w, .16*h, 6))
    _place(s, start, angle, x, y, d)


def _grim_harvest(s):
    # The reaper's hook cups a still-beating heart.
    start = len(s.bm.verts)
    s.tube([(0, -53, -4), (0, -47, -4), (0, -37, -4), (0, 41, -4), (0, 50, -4)],
           GOLD, [3, 6, 4, 4, 2])
    for v in (-34, -22, 12):
        s.tube([(0, v, -4), (0, v+7, -4)], STEEL, 5)
    _place(s, start, 24, 17)
    blade(s, [(43, 23, 0, 4, 4), (25, 32, 1, 11, 7), (9, 36, 1, 11, 8),
              (-10, 35, 2, 10, 7), (-28, 28, 1, 8, 6), (-42, 14, 0, 5, 4),
              (-51, -12, -1, .5, .6)], SILVER)
    s.jewel(30, 31, 6, 7, 8)
    heart = [(0, 12), (8, 19), (17, 19), (24, 12), (25, 3), (20, -7), (0, -26),
             (-20, -7), (-25, 3), (-24, 12), (-17, 19), (-8, 19)]
    _boss(s, -12, -7, 1, heart, GEM, 11)
    cross = [(-4, 12), (4, 12), (4, 4), (12, 4), (12, -4), (4, -4),
             (4, -12), (-4, -12), (-4, -4), (-12, -4), (-12, 4), (-4, 4)]
    s.plate([(u-12, v-7) for u, v in cross], SILVER, 9, 16, 1.3, GOLD)


def _blender(s):
    for angle in (0, 120, 240):
        start = len(s.bm.verts)
        blade(s, [(1, 5, -3, 6, 4), (17, 16, 0, 11, 7), (21, 27, 1, 12, 8),
                  (15, 37, 2, 9, 6), (3, 44, 2, 6, 5), (-19, 47, 0, .6, .5)], SILVER)
        _arc(s, 0, 0, -4, 42, 42, -6, 51, 2.4, GOLD, 5)
        _place(s, start, angle)
    _boss(s, 0, 0, 1, ellipse(0, 0, 18, 18, 9), STEEL)
    s.jewel(0, 0, 9, 13, 13, GEM, 6)


def _sharp_claws(s):
    # Three polished rake marks. Leave dark slits right through the casting.
    for i in (-1, 0, 1):
        start = len(s.bm.verts)
        blade(s, [(-9, 51, -2, .5, .6), (-1, 33, 0, 6, 5), (3, 15, 2, 9, 7),
                  (4, -6, 1, 7, 6), (1, -28, -1, 4, 3), (-9, -57, -3, .5, .5)], SILVER)
        s.jewel(3, 17, 7, 4.8, 9, GEM, 4)
        _place(s, start, 35, 18*i, -14*i, -4*abs(i), 1-.14*abs(i))
    _spark(s, 6, 29, 9, 11, 16, SILVER)
    _spark(s, -27, -22, 6, 7, 10)


def _iron_claws(s):
    for i in (-1, 0, 1):
        start = len(s.bm.verts)
        blade(s, [(0, -11, -2, 8, 5), (0, 6, 2, 12, 9), (0, 23, 3, 10, 8),
                  (-2, 39, 3, 6, 6), (-8, 55, 0, .6, .5)], SILVER)
        s.cut([(-5, 0), (0, 30), (5, 0), (0, -6)], STEEL, 5, 9, (0, 7, 12))
        _place(s, start, i*12, 24*i, -10*abs(i))
    cuff = [(-40, 10), (0, 15), (40, 10), (35, -6), (22, -22), (-22, -22), (-35, -6)]
    _boss(s, 0, -20, 2, cuff, STEEL)
    for i in (-1, 0, 1):
        _boss(s, 24*i, -13-4*abs(i), 8, ellipse(0, 0, 12, 14, 6, pi/2), SILVER, 7)
        s.jewel(24*i, -13-4*abs(i), 14, 6, 7, GOLD if i else GEM, 6)
    s.tube([(-23, -39, 7), (0, -42, 8), (23, -39, 7)], SILVER, 4)


def _big_claws(s):
    # An outsized horn swells from the fluted socket and reaches past the spurs.
    blade(s, [(-35, -29, -2, 10, 7), (-25, -12, 0, 18, 11), (-15, 7, 1, 20, 12),
              (-1, 22, 1, 16, 10), (17, 33, 0, 10, 7), (35, 39, -2, 5, 4),
              (55, 42, -3, .6, .5)], SILVER)
    _boss(s, -33, -27, 0, [(-16, 7), (-9, 17), (17, 4), (18, -9), (4, -17), (-12, -11)], STEEL)
    for i in (0, 1):
        s.tube([(-48+i*5, -24+i*9, 2), (-35+i*5, -29+i*9, 8), (-20+i*7, -36+i*9, 1)],
               SILVER if not i else GOLD, [4, 6, 4])
    for i in range(3):
        s.tube([(-39+3*i, -9+7*i, 4), (-30+3*i, -11+7*i, 9),
                (-21+3*i, -16+7*i, 11), (-10+3*i, -17+7*i, 6)], GOLD, [1, 2, 2, .6], 6)
    s.jewel(-30, -21, 12, 10, 12, GEM, 6)
    for x, y in [(-43, -16), (-17, -27)]:
        s.jewel(x, y, 8, 4, 4, GOLD, 6)
    for i in (0, 1):
        _chevron(s, 16+14*i, -9+9*i, 1, 57, 16, 10, GEM if i else GOLD)


def _time_claws(s):
    blade(s, [(-50, -32, 0, .6, .5), (-32, -14, -1, 7, 6), (-11, -3, -3, 9, 6),
              (14, 6, -3, 9, 6), (33, 17, -1, 6, 5), (50, 37, 0, .5, .6)], SILVER)
    # Turn the two bulbs down to one narrow throat; the wound trickles through.
    s.loft([[(x, y, z) for x, z in ellipse(0, 0, r, .48*r, 12)]
            for y, r in [(-31, 21), (-21, 20), (-13, 14), (-3, 4), (3, 4),
                         (13, 14), (21, 20), (31, 21)]], STEEL,
           [STEEL, SILVER, SILVER, GOLD, SILVER, SILVER, STEEL])
    for side in (-1, 1):
        y = side*36
        s.tube([(-31, y, 1), (-24, y, 1), (24, y, 1), (31, y, 1)], GOLD, [4, 7, 7, 4])
        s.tube([(side*26, -35, 1), (side*26, 0, 1), (side*26, 35, 1)], GOLD, [3, 2, 3])
        s.jewel(side*26, 0, 1, 5, 6)
    s.cut([(-15, 23), (15, 23), (0, 3)], GEM, 4, 9, (0, 17, 14))
    s.cut([(-17, -29), (17, -29), (0, -15)], GEM, 6, 10, (0, -24, 14))
    s.jewel(0, -7, 3, 3.8, 7)


def _bleed_claws(s):
    for i in (0, 1):
        start = len(s.bm.verts)
        blade(s, [(-46, -21, 1, .6, .6), (-35, 1, 2, 8, 5), (-20, 15, 3, 11, 8),
                  (1, 24, 2, 10, 7), (20, 29, 0, 6, 5), (43, 39, -2, .5, .6)], SILVER)
        _place(s, start, 0, -3+12*i, 9-23*i, i*2, 1-.1*i)
    drop = [(0, 23), (7, 8), (11, -2), (9, -10), (4, -14), (-4, -14),
            (-9, -10), (-11, -2), (-7, 8)]
    for x, y, k in [(-19, -32, .7), (5, -25, 1.1), (28, -13, .73)]:
        _boss(s, x, y, 3, [(u*k, v*k) for u, v in drop], GEM, 10*k)
        s.jewel(x-4*k, y-5*k, 3+9*k, 2*k, 3*k, SILVER, 5)


def _bolt(s, x, y, d, angle, scale, metal):
    start = len(s.bm.verts)
    path = [(2, 38), (23, 38), (6, 8), (22, 11), (-13, -39), (-6, -6), (-22, -10)]
    s.plate(path, metal, -3, 4, 1.5, GOLD)
    s.cut([(3, 35), (17, 35), (-15, -5)], metal, 3, 4.2, (4, 23, 8))
    s.cut([(-3, 4), (16, 7), (-10, -30)], metal, 3, 4.2, (2, 0, 8))
    _place(s, start, angle, x, y, d, scale)


def _storm_claws(s):
    _dagger(s, -18, -19, -1, 43, 1.34)
    _bolt(s, 8, 3, 8, -42, 1.19, GEM)
    _bolt(s, -29, 14, 0, -15, .56, SILVER)
    _spark(s, 30, 23, 7, 9, 14, GOLD)


def _melee_shockwave(s):
    _arc(s, -10, 0, 1, 44, 51, -92, 92, 13, SILVER, 14)
    _arc(s, -31, 0, -2, 36, 40, -87, 87, 8, GEM, 12)
    for side in (-1, 1):
        blade(s, [(-51, 18*side, -1, .5, .5), (-33, 17*side, 0, 4, 3),
                  (-16, 14*side, 1, 3, 2), (0, 8*side, 1, .4, .4)], GOLD)
    s.jewel(34, 0, 10, 7, 12, GEM, 4)


def _brawler(s):
    # Front of a clenched, plated fist. Shorten the little finger and curl
    # the thumb back across the folded fingers, leaving the knuckles proud.
    _boss(s, 0, -4, -6, [(-40, 21), (31, 24), (40, -6), (21, -30), (-24, -30), (-40, -10)], STEEL)
    finger = [(-9, 11), (-6, 18), (5, 18), (9, 12), (9, -8), (4, -16), (-6, -14), (-9, -8)]
    for i, y in enumerate((15, 22, 25, 22)):
        x = -32+19*i
        _boss(s, x, y, 0, finger)
        s.tube([(x-6, y-4, 8), (x, y-5, 10), (x+6, y-4, 8)], GOLD, 1.7, 6)
    _boss(s, 18, -3, 7, [(-27, 2), (-22, 11), (14, 13), (26, 4), (23, -10),
                          (6, -24), (-3, -22), (-11, -12), (-4, -6), (-19, -6)], SILVER, 9)
    _boss(s, -3, -34, 2, [(-27, 12), (27, 12), (30, -10), (0, -15), (-30, -10)], STEEL, 8)
    s.jewel(-3, -34, 9, 12, 11, GEM, 4)
    for side in (-1, 1):
        s.jewel(-3+side*20, -33, 9, 4, 4, GOLD, 6)


def _fleet_roll(s):
    # Winged sabaton riding a renewed turn; paired stones count the charges.
    _arc(s, 0, 0, -4, 44, 43, 178, 403, 5, GOLD, 13)
    boot = [(-19, 23), (13, 23), (8, -2), (17, -9), (31, -13), (35, -21),
            (25, -25), (1, -25), (-7, -21), (-18, -24), (-24, -19), (-22, -8)]
    s.plate(boot, STEEL, -7, 3, 2, GOLD)
    _boss(s, 14, -16, 2, [(-17, 6), (-5, 10), (15, 3), (19, -4), (6, -8), (-12, -6)])
    for i in range(3):
        blade(s, [(-6, 1+i*4, i, 4, 3), (-19, 5+i*9, 2+i, 7, 5),
                  (-33, 8+i*12, 3+i, 6, 4), (-51+i*3, 13+i*17, 1+i, .5, .5)], SILVER)
    s.jewel(-7, 0, 6, 10, 10)
    s.jewel(17, 28, 0, 8, 11, GEM, 4)


def _heavy_throw(s):
    _arc(s, -26, 3, -6, 43, 40, 127, 2, 4, GOLD, 8)
    _arc(s, -25, 0, -6, 31, 30, 130, 0, 2.5, SILVER, 7)
    for angle in (0, 90, 180, 270):
        start = len(s.bm.verts)
        s.cut([(-11, 18), (0, 39), (11, 18), (0, 12)], SILVER, -6, 0, (0, 23, 10))
        _place(s, start, angle, 9, -10)
    _boss(s, 9, -10, 0, ellipse(0, 0, 29, 29, 12), STEEL, 15)
    for a in (0, 90):
        start = len(s.bm.verts)
        s.tube([(-27, 0, 5), (-16, 0, 13), (0, 0, 15), (16, 0, 13), (27, 0, 5)], SILVER, 4)
        _place(s, start, a, 9, -10)
    s.jewel(9, -10, 17, 10, 10)
    _chevron(s, -34, -23, 2, 180, 13, 12, GEM)


def _sticky_throw(s):
    # Amber runs from the point of impact; the pin doubles as a clock hand.
    splash = [(-41, 12), (-20, 9), (-22, 26), (-8, 17), (13, 21), (13, 6), (38, 10),
              (22, -3), (31, -13), (9, -11), (-5, -18), (-18, -10), (-40, -15), (-27, -1)]
    s.plate([(x-4, y-10) for x, y in splash], GEM, -8, -2, 1.8, GOLD)
    for x, y in [(-32, -36), (-8, -45), (17, -34)]:
        s.tube([(x, -14, -4), (x, y+7, -4), (x, y, -4)], GEM, [6, 2, 4])
        s.jewel(x, y, -6, 5, 6)
    _boss(s, -10, -6, 0, ellipse(0, 0, 21, 21, 20), STEEL, 6)
    s.ring(-10, -6, 5, 18, 2.6, GOLD, 20)
    s.tube([(-10, 7, 8), (-10, -6, 8), (-20, -10, 8)], SILVER, 2.2)
    _dagger(s, 29, 30, 7, 227, .82)
    s.jewel(-10, -6, 10, 5, 5)


def _eruption(s, x, y, d, scale, metal):
    start = len(s.bm.verts)
    for i in (-2, -1, 0, 1, 2):
        first = len(s.bm.verts)
        s.cut([(-8, 13), (0, 43-abs(i)*4), (8, 13), (0, -4)],
              metal if i%2 == 0 else GOLD, -5, 0, (0, 15, 9))
        _place(s, first, 32*i, 5*i, 0, -3*abs(i))
    s.jewel(0, 2, 3, 11, 14, GEM, 6)
    _place(s, start, 0, x, y, d, scale)


def _wide_burst(s):
    _eruption(s, 0, -6, 0, 1, SILVER)
    for side in (-1, 1):
        _chevron(s, side*46, -11, 1, side*90, 14, 11, SILVER)
    _arc(s, 0, -8, -6, 43, 20, 8, 172, 3, GOLD)
    _arc(s, 0, -8, 6, 43, 20, 188, 352, 4.5)
    _arc(s, 0, -7, 8, 29, 10, 179, 361, 2.5, GEM)


def _braced_guard(s):
    shield = [(0, 49), (19, 39), (42, 35), (39, 3), (30, -21), (16, -37),
              (0, -51), (-16, -37), (-30, -21), (-39, 3), (-42, 35), (-19, 39)]
    _boss(s, 0, 0, -5, shield, SILVER, 12)
    _boss(s, 0, 0, 4, [(x*.77, y*.77) for x, y in shield], STEEL, 6)
    for side in (-1, 1):
        s.tube([(33*side, 29, 7), (0, 1, 11), (-21*side, -23, 9)], SILVER, [6, 5, 4])
        s.jewel(32*side, 28, 11, 4, 4, GOLD, 6)
    _bolt(s, 0, 3, 14, 0, .78, GEM)


def _throw_shove(s):
    for i in range(2):
        x, h = 17+i*17, 39-i*6
        _chevron(s, x, 0, -1, 90, h, 18, SILVER if i else GOLD)
        for side in (-1, 1):
            s.tube([(x-18, side*h, 0), (x+6, side*h*.33, 2), (x+18, 0, 0)],
                   GOLD, [.65, 2.3, 1.5], 6)
    _arc(s, -11, 0, -6, 24, 30, -117, 117, 4, SILVER, 9)
    _dagger(s, -28, 0, 2, 90, .77)
    for side in (-1, 1):
        s.tube([(-52, side*22, 0), (-29, side*21, 1), (-6, side*19, 0)], GOLD, [.5, 3, 1])
    _spark(s, 13, 0, 8, 13, 21)
    s.jewel(13, 0, 11, 7, 9, GEM, 6)


def _throw_burst(s):
    # Eight individual splinters, not the six intact knives of Ring of Daggers.
    for i in range(8):
        start = len(s.bm.verts)
        s.cut([(-7, 25), (3, 51), (7, 23), (0, 13)], SILVER, -4, 2, (1, 26, 10))
        s.jewel(10, 19, 0, 2.8, 5, GOLD, 4)
        _place(s, start, 45*i, d=-3*(i%2))
    _boss(s, 0, 0, 0, ellipse(0, 0, 16, 16, 8), GOLD)
    _spark(s, 0, 0, 10, 15, 17)
    s.ring(0, 0, -5, 25, 2, GEM, 24)


def _throw_ring(s):
    # A forward fan growing from the open side of a broken ring.
    _arc(s, 0, -19, -4, 27, 25, 145, 395, 5, GOLD, 13)
    for angle in (-80, -48, -16, 16, 48, 80):
        a = radians(angle)
        _dagger(s, 28*sin(a), 28*cos(a)-17, 0, angle, .48)
    s.jewel(0, -33, 2, 12, 12, GEM, 6)
    _spark(s, 0, -32, 11, 7, 10, SILVER)


def _grenadier(s):
    # Two extra charges hanging by their collars from a buckled bandolier.
    s.plate([(-47, 29), (47, 29), (49, 10), (-48, 10)], STEEL, -9, -1, 2.8, GOLD)
    for side in (-1, 1):
        x = side*23
        s.tube([(x, 7, 0), (x, 24, 1), (x-side*5, 34, 1), (x-side*15, 38, 1)], GOLD, 2.8)
        _spark(s, x-side*15, 38, 2, 7, 10)
        s.tube([(x, -2, 0), (x, 7, 0), (x, 13, 0)], GOLD, [9, 10, 7])
        _boss(s, x, -19, 0, ellipse(0, 0, 22, 23, 12), SILVER, 12)
        for y in (-26, -12):
            s.tube([(x-19, y, 5), (x, y-3, 12), (x+19, y, 5)], STEEL, 2.7)
        s.jewel(x, -20, 11, 6, 9, GEM, 4)
    _boss(s, 0, 18, 1, [(-11, 10), (11, 10), (11, -10), (-11, -10)], GOLD, 6)
    s.jewel(0, 18, 6, 7, 7, GEM, 4)
    _place(s, 0, -11)


def _double_throw(s):
    for side in (-1, 1):
        _dagger(s, side*15-7, -12, 0, side*23, 1)
        _spark(s, side*35, -24, 0, 8, 13)
    _arc(s, -6, 0, -7, 44, 39, 205, 340, 4, GOLD)


def _melee_throw(s):
    # A second blade flies out of the point where the cut lands.
    _arc(s, -14, 4, -4, 47, 42, 90, 302, 8)
    _dagger(s, 8, -6, 4, 39, .97)
    _spark(s, -12, -23, 14, 20, 26)
    _spark(s, -19, 26, 0, 6, 9, GOLD)


def _cold_throw(s):
    for i in range(6):
        start = len(s.bm.verts)
        s.cut([(-8, 24), (0, 56), (8, 24), (0, 10)], GEM, -8, -3, (0, 30, 4))
        _chevron(s, 0, 32, -2, 180, 14, 6, SILVER)
        _place(s, start, i*60)
    _dagger(s, -10, -14, 9, 30, 1.17)


def _fire_throw(s):
    flame = [(-46, -31), (-44, 15), (-26, 0), (-34, 37), (-8, 20), (14, 55),
             (24, 12), (46, 25), (38, -10), (9, -35), (-14, -43)]
    s.plate(flame, GEM, -10, -3, 2, GOLD)
    _dagger(s, -11, -9, 5, 44, 1.1)
    _spark(s, 32, -28, 2, 9, 14)


def _nature_throw(s):
    for side in (-1, 1):
        leaf = [(side*x, y) for x, y in [(0, -20), (9, 10), (49, 31), (40, -5), (24, -20)]]
        s.cut(leaf, GEM, -9, -3, (side*23, 1, 8))
        s.tube([(side*5, -20, 4), (side*23, 1, 8), (side*47, 29, -2)], GOLD, [3, 2, .5])
        s.jewel(side*31, -31, 2, 7, 10, GEM, 5)
    _dagger(s, 0, -10, 7, 0, 1.1)


def _quick_throw(s):
    _arc(s, 0, 0, -4, 42, 42, -84, 145, 5, GOLD, 18)
    for i in range(3):
        _chevron(s, 3 + i*12, -31 + i*12, 0, 45, 17, 7, GEM)
    _dagger(s, -16, -6, 5, 45, 1.03)
    _spark(s, -37, 17, 2, 9, 12)


def _triple_throw(s):
    for i in (-1, 0, 1):
        start = len(s.bm.verts)
        _dagger(s, 0, 0, 0, 0, 1 if not i else .74)
        s.tube([(0, -55, -2), (0, -39, -2), (0, -24, -2)], GOLD, [.4, 2.7, 1])
        _place(s, start, 36+i*6, 22*i-8, -16*i-7, -6*abs(i))


def _layered_throw(s):
    # Two distinct fronts; the smaller aftershock rises behind the first.
    for y, d, k, metal in [(19, -6, .7, GEM), (-28, 4, 1.08, SILVER)]:
        _eruption(s, 0, y, d, k, metal)
        _arc(s, 0, y, d+6, 40*k, 12*k, 170, 370, 5*k, metal, 11)
    for side in (-1, 1):
        _spark(s, side*36, 26, 0, 6, 9, GOLD)


def _repulsion(s):
    _arc(s, 0, -13, 0, 31, 31, -38, 246, 7, SILVER, 15)
    _arc(s, 0, -13, 1, 17, 17, 125, 382, 5, GEM, 12)
    for side in (-1, 1):
        start = len(s.bm.verts)
        s.tube([(0, 49, -3), (0, 29, -3), (4, 14, -3), (12, 8, -3), (30, 7, -3)],
               GOLD, [.5, 2, 3, 3, 3])
        s.cut([(17, 19), (45, 7), (17, -4), (24, 7)], SILVER, -6, 0, (30, 7, 7))
        _place(s, start, 0 if side > 0 else 180, 7*side, 13 if side < 0 else 0)
    _spark(s, 0, 23, 7, 12, 14)


def _black_hole(s):
    for i in range(3):
        start = len(s.bm.verts)
        blade(s, [(-10, 15, 0, 2, 2), (-21, 6, 2, 5, 4), (-26, -9, 2, 8, 6),
                  (-22, -24, 1, 9, 6), (-9, -36, -2, 7, 4), (10, -42, -4, 4, 3),
                  (32, -42, -5, .6, .5)], SILVER)
        s.jewel(-37, -22, 1, 4, 7, GEM, 4)
        _place(s, start, i*120)
    # Recessed event horizon with a hot lip and no bright central stone.
    s.loft([[(x, y, d) for x, y in ellipse(0, 0, r, r, 24)]
            for r, d in [(15, -9), (23, -4), (23, 4), (20, 8), (16, 7), (13, -4)]],
           STEEL, [STEEL, GOLD, GEM, GEM, STEEL])
    s.ring(0, 0, 8, 19, 1.6, GEM, 24)


def _ability_ring(s):
    # Fast recharge: two chasing arrows orbit a lightning signet.
    for angle in (0, 180):
        start = len(s.bm.verts)
        _arc(s, 0, 0, -4, 44, 44, -70, 67, 5, SILVER, 10)
        s.cut([(28, 50), (-3, 46), (17, 27), (16, 39)], GOLD, -7, -1, (13, 43, 6))
        _place(s, start, angle)
    s.tube([(x, y, -3) for x, y in ellipse(0, -6, 24, 24, 24)], GOLD, 6, loop=True)
    _boss(s, 0, 9, 0, ellipse(0, 0, 24, 23, 8, pi/8), STEEL)
    _bolt(s, 0, 9, 10, 0, .55, GEM)


def _ammo_ring(s):
    # A single returning knife above a cupped palm, inside the roll's wake.
    _arc(s, 0, 3, -5, 45, 43, -20, 208, 5.5, GOLD, 15)
    _dagger(s, -11, 1, 1, 53, .75)
    for i in range(3):
        blade(s, [(-22, -28, -4+i*3, 6, 4), (3+i*3, -27-i*3, -2+i*3, 7, 5),
                  (19+i*4, -20-i*3, -1+i*3, 6, 4), (31+i*4, -5-i*5, -1+i*3, 2, 2)], SILVER)
    _boss(s, -13, -25, 2, [(-15, 3), (-4, 11), (18, 13), (24, 8), (14, 1),
                             (7, -10), (-6, -15)], SILVER, 8)
    s.tube([(-34, -22, 4), (-26, -32, 8), (-18, -43, 3)], GOLD, 6)
    s.jewel(-26, -33, 10, 8, 9, GEM, 6)


def _dagger_dash(s):
    _arc(s, -22, 0, -4, 20, 22, 20, 345, 6, GEM, 13)
    for i in range(-2, 3):
        a = radians(i*23)
        x, y = -14+34*cos(a), 34*sin(a)
        _dagger(s, x, y, 2-abs(i)*3, 90-i*23, .52-.035*abs(i))
        s.tube([(-52+6*abs(i), y*.85, -6), (x-22, y*.95, -5), (x, y, -4)],
               GOLD, [.45, 2.6, 1], 6)


def _parry_master(s):
    # Crossed guards at the instant of contact; the gold arc marks the window.
    _arc(s, 0, 1, -7, 42, 42, 32, 148, 4, GOLD)
    for a in range(-2, 3):
        start = len(s.bm.verts)
        s.tube([(0, 35, 0), (0, 47, 0)], SILVER, [1.5, 3], 6)
        _place(s, start, a*20)
    for side in (-1, 1):
        _dagger(s, side*23, -22, side*4, -side*46, .98)
    _spark(s, 0, 1, 10, 22, 26, GOLD)
    s.jewel(0, 1, 13, 9, 11, GEM, 4)


def _spinning_blade(s):
    for angle in (0, 180):
        start = len(s.bm.verts)
        blade(s, [(0, 1, -2, 7, 5), (9, 15, 1, 13, 9), (21, 29, 1, 12, 8),
                  (32, 36, 1, 8, 6), (47, 39, -1, .6, .6)], SILVER)
        s.cut([(-7, 4), (-21, 25), (-4, 19), (8, 11)], GOLD, -6, 0, (-6, 14, 7))
        _arc(s, 0, 0, -5, 45, 46, 71, 206, 4.5, GEM, 10)
        _place(s, start, angle)
    _boss(s, 0, 0, 3, ellipse(0, 0, 16, 16, 10), STEEL)
    s.jewel(0, 0, 12, 11, 11, GEM, 6)


def _homing_blades(s):
    # The tang follows the bend; the point seeks the off-centre bull's-eye.
    blade(s, [(-49, -32, -5, .5, .5), (-45, -6, -3, 4, 3), (-36, 15, -1, 7, 5),
              (-22, 29, 0, 9, 6), (-5, 34, 1, 8, 6), (12, 30, 2, 6, 5),
              (23, 18, 3, 4, 3)], GEM)
    _arc(s, -7, 0, -5, 44, 45, 73, 173, 2.7, GOLD, 8)
    s.ring(26, -25, -1, 20, 3.6, SILVER, 24)
    for side in (-1, 1):
        s.tube([(26+side*13, -25, 1), (26+side*27, -25, 1)], GOLD, 2.6, 6)
    s.jewel(26, -25, 0, 10, 10)
    _dagger(s, 18, 22, 5, 163, .62)


RECIPES = {
    'grim_harvest': _grim_harvest, 'blender': _blender, 'sharp_claws': _sharp_claws,
    'iron_claws': _iron_claws, 'big_claws': _big_claws, 'time_claws': _time_claws,
    'bleed_claws': _bleed_claws, 'storm_claws': _storm_claws, 'melee_shockwave': _melee_shockwave,
    'brawler': _brawler, 'fleet_roll': _fleet_roll, 'heavy_throw': _heavy_throw,
    'sticky_throw': _sticky_throw, 'wide_burst': _wide_burst, 'braced_guard': _braced_guard,
    'throw_shove': _throw_shove, 'throw_burst': _throw_burst, 'throw_ring': _throw_ring,
    'grenadier': _grenadier, 'triple_throw': _triple_throw, 'layered_throw': _layered_throw,
    'double_throw': _double_throw, 'melee_throw': _melee_throw, 'quick_throw': _quick_throw,
    'cold_throw': _cold_throw, 'fire_throw': _fire_throw, 'nature_throw': _nature_throw,
    'repulsion': _repulsion, 'black_hole': _black_hole, 'ability_ring': _ability_ring,
    'ammo_ring': _ammo_ring, 'dagger_dash': _dagger_dash, 'parry_master': _parry_master,
    'spinning_blade': _spinning_blade, 'homing_blades': _homing_blades,
}

TINTS = {
    'grim_harvest': 'ed3958', 'blender': 'ff9f32', 'sharp_claws': 'ee5244',
    'iron_claws': '78c5ff', 'big_claws': 'ff873b', 'time_claws': 'f0566f',
    'bleed_claws': 'e51d43', 'storm_claws': '57caff', 'melee_shockwave': '74f5eb',
    'brawler': 'ff6432', 'fleet_roll': '60f0d4', 'heavy_throw': 'ff773a',
    'sticky_throw': 'ffa52f', 'wide_burst': 'ff633e', 'braced_guard': '7dea90',
    'throw_shove': '77c9ff', 'throw_burst': 'ffb331', 'throw_ring': 'f36a46',
    'grenadier': 'ff5533', 'triple_throw': '6bdcff', 'layered_throw': 'ff7342',
    'double_throw': '61efae', 'melee_throw': 'ffae48', 'quick_throw': '52f4df',
    'cold_throw': '72daff', 'fire_throw': 'ff5424', 'nature_throw': '85ed38',
    'repulsion': '72e3fb', 'black_hole': 'b36bff', 'ability_ring': '73edbb',
    'ammo_ring': '61d5ff', 'dagger_dash': '52f6dd', 'parry_master': 'f4aa33',
    'spinning_blade': 'fc7352', 'homing_blades': 'ef4f88',
}
