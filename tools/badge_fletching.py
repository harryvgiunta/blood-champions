"""Fletching, oils and on-hit miracles. Reliefs in the portal seal frame."""
from math import cos, hypot, pi, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_rewards import blade, heart_outline, petal


def _axis(start, end):
    """Coordinates along a flight, measured back from its tip and across it."""
    x, y = end
    dx, dy = start[0] - x, start[1] - y
    length = hypot(dx, dy)
    u, v = dx / length, dy / length

    def at(back, side=0):
        return x + back*u - side*v, y + back*v + side*u

    return at


def _point(s, start, tip, length, width, d, metal=SILVER):
    p = _axis(start, tip)
    outline = [p(0), p(.54*length, .72*width), p(length, width), p(.73*length),
               p(length, -width), p(.54*length, -.72*width)]
    h = min(9, .56*width)
    s.cut(outline, metal, d-h, d+1, (*p(.5*length), d+h), GOLD)
    if width >= 11:
        for k in (-1, 1):
            edge = [(*p(length*t, k*width*w), d+z) for t, w, z in
                    ((.1, .12, 1), (.54, .7, 1.3), (.76, .81, 1.5), (.99, .99, 1))]
            s.tube(edge, GOLD if metal == SILVER else SILVER, [.35, 1.25, 1.1, .35], 6)
    s.cut([p(.14*length), p(.56*length, .23*width), p(.83*length), p(.56*length, -.23*width)],
          GOLD, d, d+h*.68, (*p(.53*length), d+h+2), STEEL)
    s.jewel(*p(.59*length), d+h, .27*width, .27*width, GEM, 6)


def _dart(s, tail, tip, length, width, d=0, metal=SILVER):
    """A pair of swept vanes, bound shaft and a folded, barbed point."""
    p = _axis(tip, tail)
    r = .27*width
    stop = hypot(tail[0]-tip[0], tail[1]-tip[1]) - .52*length
    s.tube([(*p(t), d) for t in (0, r, 4*r, stop-2*r, stop)], GOLD, [r, 1.25*r, r, r, 1.45*r])
    # Silver binding above the feathers, with a dark notch between wraps.
    s.loft([[(*p(t*r, a), d+b) for a, b in ellipse(0, 0, w*r, w*r, 8)]
            for t, w in ((5, 1), (5.3, 1.34), (5.9, 1.24), (6.4, 1.34), (6.8, 1))],
           GOLD, [SILVER, STEEL, GOLD, SILVER])
    for side in (-1, 1):
        vane = [p(r), p(-r, side*2.9*r), p(r*3, side*2.7*r), p(r*7)]
        s.cut(vane, SILVER, d-r, d+1, (*p(2.8*r, side*1.45*r), d+r+2))
    _point(s, tail, tip, length, width, d, metal)


def _sweep(s, stations, d=0, metal=SILVER):
    # Each station gives centre and half-width. Fold the silver up into a
    # high ridge with a gilt vein; taper both metals into the same fine tip.
    blade(s, [(x, y, d, w, min(9, .76*w)) for x, y, w in stations], metal)


def _curl(s, x, y, r, start, end, width, d, metal=SILVER, n=13):
    arc = []
    for i in range(n):
        t = i / (n-1)
        a = start + t*(end-start)
        arc.append((x + r*cos(a), y + r*sin(a), .45 + width*t))
    _sweep(s, arc, d, metal)


def _star(s, x, y, r, d, metal=SILVER, rays=4):
    points = []
    for i in range(2*rays):
        a = i*pi/rays + pi/2
        k = .33 if i % 2 else 1
        points.append((x + r*k*cos(a), y + r*k*sin(a)))
    s.cut(points, metal, d-4, d, (x, y, d+min(8, r*.6)))


def _drop(s, x, y, w, d, metal=GEM, lean=0):
    """Pear-cut stone, with a dark seat and a gold lip following the point."""
    rim = [(0, 2.1), (.42, 1.05), (.9, .26), (1, -.23), (.81, -.74), (.46, -1.04),
           (0, -1.14), (-.46, -1.04), (-.81, -.74), (-1, -.23), (-.9, .26), (-.42, 1.05)]
    h = min(w, 14)
    petal(s, rim, lambda a, b: (x + w*(a + lean*b), y + w*b),
          [(.89, d-.5*h), (1, d), (.87, d+.28*h), (.68, d+.65*h), (.31, d+.9*h)],
          [STEEL, GOLD, metal, metal])


def broadhead(s):
    # Long negative notches separate the two recurved wings from the socket.
    s.tube([(0, y, -2) for y in (-50, -46, -37, -31, -25, -9)], GOLD, [7, 10, 8, 12, 11, 8])
    for y in (-45, -34):
        s.tube([(0, y-2, -2), (0, y+2, -2)], STEEL, 10.3 if y == -45 else 12.2)
    for side in (-1, 1):
        wing = [(side*x, y) for x, y in [(0, 51), (27, 10), (41, -33), (14, -14), (0, -25)]]
        s.cut(wing, SILVER, -7, 1, (side*16, 2, 11))
        _sweep(s, [(side*6, 30, .4), (side*19, 4, 3), (side*34, -23, .5)], 6, GOLD)
        s.tube([(side*x, y, d) for x, y, d in [(1, 46, 2), (14, 22, 3), (25, 7, 4), (39, -30, 2)]],
               SILVER, [.4, 1.8, 2.1, .45])
        s.jewel(side*17, -6, 8, 3.7, 5, GEM, 6)
    s.cut([(0, 49), (13, -9), (0, -33), (-13, -9)], STEEL, -5, 8, (0, -5, 12))
    s.jewel(0, -6, 10, 9, 20, GEM, 6)
    s.jewel(0, -29, 9, 4, 4, SILVER, 4)


def steady_draw(s):
    # Drawn bow, its taut string anchored in a little three-rooted knot.
    for k in (-1, 1):
        s.tube([(k*48, 2, -4), (0, -34, -4)], GOLD, 1.65, 6)
        _sweep(s, [(0, 13, 5), (k*14, 17, 8), (k*26, 16, 6), (k*41, 6, 4),
                   (k*48, 4, 3), (k*51, 10, .55)], -1)
        s.jewel(k*28, 15, 3, 3.8, 3.8, GEM, 6)
        _sweep(s, [(0, -29, 5), (k*11, -38, 6), (k*23, -39, 4), (k*31, -46, .5)], 0)
    _dart(s, (0, -42), (0, 51), 30, 13, 4)
    s.jewel(0, -33, 8, 7, 9, GEM, 6)


def big_shot(s):
    # An oversized point swelling past two outward-facing expansion marks.
    _dart(s, (-34, -34), (47, 47), 66, 36, 0)
    for k in (-1, 1):
        path = [(k*x, -k*y) for x, y in [(9, 37), (32, 37), (37, 32), (37, 9), (47, 47)]]
        s.plate(path, GOLD, -5, 3, 1.4, SILVER)
        s.jewel(k*39, -k*39, 3, 4, 4, GEM, 4)


def blind_fire(s):
    # The eye is crossed out by a bright torn sash. Two darts fly wide.
    for k in (-1, 1):
        _sweep(s, [(-48, 0, 1), (-26, k*17, 5), (0, k*21, 6),
                   (26, k*17, 5), (48, 0, 1)], -3)
        _point(s, (0, 0), (k*43, k*43), 24, 11, -4, GOLD)
    s.ring(0, 0, -2, 14, 4, GOLD, 18)
    s.jewel(0, 0, -3, 13, 17, GEM, 10)
    s.jewel(0, 0, 6, 4, 12, STEEL, 4)
    sash = [(-46, 29), (-36, 44), (37, -24), (45, -43), (28, -36), (-30, 15)]
    s.plate(sash, SILVER, 8, 14, 1.7, GOLD)
    _sweep(s, [(-37, 36, .55), (-4, 6, 3.6), (35, -34, .6)], 14, STEEL)


def wind_up(s):
    # A coiled spring becomes broader with each turn, escaping as a dart.
    coil = []
    for i in range(31):
        t = i/30
        a = 3.55*pi - 3.35*pi*t
        r = 8 + 37*t
        coil.append((r*cos(a)-3, r*sin(a)-1, 2 + 5*t))
    _sweep(s, coil, -2)
    s.jewel(-3, -1, 0, 11, 11, GEM, 10)
    for i in range(3):
        a = pi*(1.22 + .18*i)
        _point(s, (0, 0), (48*cos(a)-3, 48*sin(a)), 12+i*1.8, 6+i, 1, GOLD)
    _point(s, (18, 41), (48, 4), 35, 17, 3)


def streak(s):
    # Three successively larger impacts on the same climbing, incandescent wake.
    for x, y, r in [(-31, -23, 12), (-3, -5, 17), (26, 21, 27)]:
        _sweep(s, [(x-r*1.7, y-r*1.9, .45), (x-r, y-r*1.5, r*.23),
                   (x-r*.4, y-r*.7, r*.36), (x, y, 2)], -5, GOLD)
        _star(s, x, y, r, 1, SILVER, 6)
        s.jewel(x, y, 5, r*.38, r*.42, GEM, 6)
    _sweep(s, [(-48, 8, .5), (-23, 11, 3), (-1, 24, 4), (12, 43, .55)], -3, GOLD)


def ricochet(s):
    _sweep(s, [(-48, 29, 1), (-32, 9, 5), (-9, -26, 7)], -3, GOLD)
    _sweep(s, [(-9, -26, 6), (13, 3, 7), (34, 30, 5)], -2)
    _point(s, (-9, -26), (45, 45), 39, 19, 1)
    _star(s, -9, -25, 24, 2, SILVER, 6)
    s.jewel(-9, -25, 6, 9, 9)
    for k in (-1, 1):
        _sweep(s, [(-9+15*k, -36, 4), (-9+26*k, -35, 3), (-9+39*k, -33, .45)], -4, GOLD)


def fast_shot(s):
    # A low, almost level flight with swept falcon primaries as fletching.
    for k in (-1, 1):
        for i in range(3):
            _sweep(s, [(16-12*i, 2, 5), (1-12*i, k*(17-i*4), 6.6-i),
                       (-17-11*i, k*(26-i*7), 5-i), (-36-7*i, k*(34-i*11), .45)], -4+2*i)
    s.tube([(-47, 0, 2), (-17, 0, 2), (29, 0, 2)], GOLD, [1, 4, 5])
    _point(s, (-45, 0), (53, 0), 47, 19, 4)


def rapid_fire(s):
    # Berserk Rate: a furious brow above three staggered slash marks.
    for k in (-1, 1):
        _sweep(s, [(k*18, 13, 9), (k*32, 18, 10), (k*41, 29, 7), (k*44, 48, .5)], -3, GOLD)
    mask = [(-32, 22), (-14, 28), (0, 20), (14, 28), (32, 22), (29, -6),
            (15, -16), (0, -10), (-15, -16), (-29, -6)]
    s.plate(mask, STEEL, -8, 1, 1.6, GOLD)
    for k in (-1, 1):
        _sweep(s, [(k*2, 3, 5), (k*15, 13, 8), (k*26, 18, 6), (k*36, 25, .6)], 4)
        s.cut([(k*5, 1), (k*25, 10), (k*20, -3), (k*12, -6)], GEM, 1, 3, (k*15, 0, 9))
    for i in range(3):
        x = 17*i - 15
        _sweep(s, [(x+3, -10, 5), (x, -20, 7), (x-7, -31, 5), (x-21, -43-9*(i == 1), .5)], -1)
    s.cut([(0, 33), (8, 10), (0, -20), (-8, 10)], GOLD, -6, 6, (0, 9, 15))
    s.jewel(0, 13, 12, 4, 8, GEM, 4)


def heavy_caliber(s):
    # A massive square-ended ram in profile. Two displaced shock fronts give
    # the hit its direction, quite separate from the spined mace projectile.
    s.tube([(-51, 0, -2), (-47, 0, -2), (-18, 0, -2)], GOLD, [7, 10, 8])
    profile = [(-30, 11, 6), (-24, 20, 9), (-19, 20, 10), (-16, 26, 12),
               (4, 26, 12), (8, 22, 9), (13, 32, 12), (21, 32, 12), (25, 27, 9)]
    s.loft([[(x, y, z) for y, z in ellipse(0, 0, w, h, 8, pi/8)] for x, w, h in profile],
           SILVER, [STEEL, GOLD, STEEL, SILVER, GOLD, STEEL, GOLD, SILVER])
    s.cut([(-8, 21), (5, 0), (-8, -21), (-21, 0)], STEEL, 6, 12, (-8, 0, 15))
    s.jewel(-8, 0, 13, 9, 14, GEM, 6)
    for k in (-1, 1):
        s.tube([(14, 23*k, 7), (14, 10*k, 11), (14, 0, 12)], SILVER, [1.1, 2, 2], 6)
        s.jewel(17, k*16, 9, 4, 4, STEEL, 6)
        s.jewel(-8, k*18, 10, 3.5, 3.5, GOLD, 6)
    for i in range(2):
        x, h = 27+12*i, 40-12*i
        _sweep(s, [(x-5, h, .6), (x+4, h*.55, 4), (x+8, 0, 5),
                   (x+4, -h*.55, 4), (x-5, -h, .6)], 0, GOLD if i else SILVER)


def bleed_shot(s):
    _drop(s, -5, -7, 26, -3)
    _dart(s, (-37, -37), (43, 37), 38, 16, 10)
    _drop(s, 22, -36, 9, 0, lean=.22)
    _drop(s, 40, -17, 5.5, -3)


def _flask(s, profile, bands):
    # Turn a vessel in shallow relief; a narrow neck is shared by the oils.
    rings = [[(x, y, z-4) for x, z in ellipse(0, 0, radius, min(12, radius*.7), 12)]
             for y, radius in profile]
    s.loft(rings, STEEL, bands)


def burn_shot(s):
    # Cinder Oil: a brazier, with a burning drop nested in three tongues.
    _flask(s, [(-47, 21), (-42, 25), (-35, 14), (-29, 26), (-14, 39), (-9, 40)],
           [GOLD, STEEL, GOLD, SILVER, GOLD])
    _sweep(s, [(-6, -12, 14), (-16, 5, 14), (-12, 23, 9), (0, 38, 6), (1, 53, .5)], -3, GOLD)
    _sweep(s, [(6, -11, 14), (21, 4, 12), (26, 19, 7), (22, 35, .5)], 0)
    _sweep(s, [(-15, -9, 7), (-31, 1, 8), (-38, 21, .6)], 0)
    _drop(s, 0, -6, 15, 6, lean=.12)
    s.jewel(0, -31, 6, 6, 6, GEM, 4)


def chill_shot(s):
    # Rime Oil: a six-armed ice flower growing out of a diamond ampoule.
    _flask(s, [(-51, 4), (-42, 14), (-19, 28), (-5, 19), (0, 12), (6, 12)],
           [GOLD, GEM, STEEL, SILVER, GOLD])
    for i in range(6):
        a = tau*i/6 + pi/2
        p = _axis((cos(a), 9+sin(a)), (0, 9))
        s.cut([p(4), p(23, 6), p(43), p(23, -6)], SILVER, -1, 5, (*p(21), 12))
        for k in (-1, 1):
            s.cut([p(15), p(23), p(33, k*14), p(24, k*11)], SILVER, -1, 4, (*p(24, k*7), 9))
    s.ring(0, 9, 9, 12, 2.5, GOLD, 16)
    s.jewel(0, 9, 8, 12, 14, GEM, 6)


def venom_oil(s):
    # Venom Oil: a stoppered, round poison bottle stamped with a fanged skull.
    _flask(s, [(-44, 19), (-40, 28), (-26, 37), (-6, 40), (10, 34), (23, 15),
               (31, 15), (32, 21), (39, 21), (40, 13), (49, 16)],
           [GOLD, GEM, GEM, GEM, STEEL, GOLD, STEEL, SILVER, GOLD, GOLD])
    skull = [(-25, -7), (-23, 6), (-14, 15), (0, 18), (14, 15), (23, 6), (25, -7),
             (21, -16), (13, -19), (9, -33), (4, -22), (-4, -22), (-9, -33), (-13, -19), (-21, -16)]
    s.plate(skull, SILVER, 5, 13, 1.65, GOLD)
    for k in (-1, 1):
        s.cut([(k*3, -6), (k*19, 3), (k*17, -10), (k*8, -13)], STEEL, 12, 13.5, (k*12, -6, 15))
        s.jewel(k*12, -6, 14, 4, 4, GEM, 6)
    s.cut([(0, -10), (4, -18), (-4, -18)], STEEL, 12, 13.4, (0, -15, 15))
    s.jewel(0, 35, 7, 6, 6, GEM, 4)


def storm_shot(s):
    # Wardens' Shot: the Watchers' winged eye discharging a single bolt.
    for k in (-1, 1):
        for i in range(3):
            _sweep(s, [(k*9, 15-5*i, 6), (k*29, 24-12*i, 7-i), (k*(50-5*i), 45-15*i, .6)], -4+i)
    bolt = [(0, 10), (19, 9), (5, -12), (23, -10), (-13, -53), (-6, -23), (-23, -26)]
    s.plate(bolt, SILVER, -6, 4, 1.6, GOLD)
    s.cut([(-15, -22), (1, -15), (15, -14), (-9, -40), (-3, -21)], GOLD, 3, 5, (0, -19, 9))
    for k in (-1, 1):
        _sweep(s, [(-31, 17, 1), (-15, 17+k*13, 5), (0, 17+k*17, 6),
                   (15, 17+k*13, 5), (31, 17, 1)], 2)
    s.jewel(0, 17, 0, 15, 16, GEM, 10)
    s.jewel(0, 17, 10, 4, 12, STEEL, 4)


def hex_shot(s):
    # Curse cut into a black spear, cradled by an upturned crescent.
    s.cut([(0, 50), (22, 11), (0, -50), (-22, 11)], STEEL, -9, 2, (0, 6, 11))
    for k in (-1, 1):
        _sweep(s, [(0, -19, 7), (k*22, -14, 9), (k*36, 0, 8),
                   (k*42, 17, 5), (k*38, 36, .5)], -2)
        s.tube([(k*29, -8, 0), (k*29, -27, 0)], GOLD, 1.65, 6)
        s.jewel(k*29, -30, -3, 6, 11, GEM, 4)
        _sweep(s, [(k*23, 28, .6), (-k*1, 4, 4.6), (-k*18, -11, 2)], 9, GOLD)
    s.jewel(0, 6, 10, 12, 18, GEM, 6)
    s.jewel(0, 6, 18, 3, 10, STEEL, 4)


def dagger_arc(s):
    # Hatchet Arc: the broad beard of the blade sweeps around a tilted haft.
    _curl(s, 0, 0, 44, 1.62, 3.8, 5, -5)
    _curl(s, 0, 0, 44, 4.82, 6.38, 5, -4, GOLD)
    s.tube([(-30, -40, -1), (-26, -35, -1), (12, 23, -1), (24, 43, -1)], GOLD, [8, 6, 5, 7])
    for i in range(3):
        x, y = -26+4*i, -34+6*i
        s.tube([(x, y, -1), (x+2, y+3, -1)], STEEL, 7.2)
    head = [(-10, 20), (1, 36), (18, 30), (30, 33), (42, 40), (48, 22), (46, 4),
            (33, -14), (25, -17), (24, -2), (16, 8), (5, 10)]
    s.plate(head, STEEL, -9, 5, 2, GOLD)
    _sweep(s, [(40, 39, 1), (41, 23, 8), (38, 6, 9), (32, -6, 6), (24, -20, .55)], 6)
    s.cut([(-8, 21), (2, 34), (32, 24), (16, 9)], SILVER, 4, 6, (12, 21, 12))
    s.jewel(12, 21, 10, 7, 8)


def arrow_nova(s):
    # Eight discrete thorns breaking free of an eight-facet core.
    for i in range(8):
        a = tau*i/8
        p = _axis((cos(a), sin(a)), (0, 0))
        outline = [p(15, -3), p(30, -8), p(52), p(33, 7), p(25, 8)]
        s.cut(outline, SILVER, -6, 0, (*p(28), 10))
        s.cut([p(18), p(28, -3), p(43), p(28, 3)], GOLD, 1, 7, (*p(28), 11))
        s.jewel(*p(21), 6, 3, 3, GEM, 4)
    s.ring(0, 0, -2, 14, 4, GOLD, 20)
    s.jewel(0, 0, 0, 14, 14)


def aura_shot(s):
    # A field left hanging in tiers above the impact, not a target reticle.
    for i in range(3):
        y, w = -30 + i*14, 47 - i*9
        s.tube([(x, b, -3-8*sin(tau*j/24)) for j, (x, b) in enumerate(ellipse(0, y, w, 13, 24))],
               SILVER if i != 1 else GOLD, 3.5, 6, loop=True)
    _dart(s, (0, 48), (0, -27), 32, 15, 7)
    for k in (-1, 1):
        _star(s, k*28, 22, 10, 0, GEM)
        s.jewel(k*40, -24, 3, 5, 5, GEM, 6)


def chain_lightning(s):
    # Blood Arc: three linked drops, with two sharp changes of direction
    # between successive recipients rather than a single descending bolt.
    for k in (-1, 1):
        arc = [(k*x, y) for x, y in [(2, 24), (35, 10), (26, 3), (43, -22),
                                      (11, 0), (20, 7), (0, 10)]]
        s.plate(arc, SILVER, -7, 2, 1.45, GOLD)
        _sweep(s, [(k*5, 19, 1), (k*26, 10, 3.8), (k*21, 1, 2.4), (k*39, -17, .45)], 2, GOLD)
        _drop(s, k*35, -29, 13, 2, lean=k*.23)
    _star(s, 0, 15, 24, -1, GOLD, 6)
    _drop(s, 0, 18, 16, 2)


def scatter_shot(s):
    # Two thinner bonus arrows flare out around the primary shaft.
    for k in (-1, 1):
        _dart(s, (k*7, -34), (k*49, 25), 28, 12, -4)
    _dart(s, (0, -42), (0, 50), 37, 17, 4)
    s.jewel(0, -30, 10, 7, 9, GEM, 6)


def piercing_wave(s):
    # The shaft actually passes between the front and back halves of each
    # hoop. The second exit wave is larger as the shot gains strength.
    for i in range(2):
        x, h = -20+27*i, 30+12*i
        hoop = [(a, b, 11*cos(tau*j/24)) for j, (a, b) in enumerate(ellipse(x, 0, 10, h, 24))]
        s.tube(hoop, SILVER, 4.2, 6, loop=True)
        for k in (-1, 1):
            s.jewel(x, k*h, 2, 5, 7, GEM, 6)
    s.tube([(-52, 0, 0), (-37, 0, 0), (38, 0, 0)], GOLD, [1, 5, 6])
    _point(s, (-52, 0), (54, 0), 31, 18, 0)


def mace_shot(s):
    s.tube([(-41, -41, -2), (-36, -36, -2), (-8, -8, -2), (4, 4, -2)], GOLD, [7, 9, 6, 9])
    for t in (-35, -29, -23):
        s.tube([(t, t, -2), (t+3, t+3, -2)], STEEL, 8.5)
    for i in range(8):
        if i == 5:
            continue
        a = tau*i/8
        p = _axis((12+cos(a), 12+sin(a)), (12, 12))
        s.cut([p(15), p(24, 8), p(41), p(24, -8)], SILVER, -7, 1, (*p(24), 10))
    petal(s, ellipse(0, 0, 29, 29, 12), lambda a, b: (12+a, 12+b),
          [(.77, -11), (1, -3), (.9, 4), (.68, 10), (.43, 13)], [STEEL, GOLD, SILVER, STEEL])
    s.jewel(12, 12, 12, 12, 12)
    for i in range(4):
        a = i*pi/2
        s.jewel(12+18*cos(a), 12+18*sin(a), 10, 4, 4, GOLD, 4)


def money_shot(s):
    # A flying crown coin. Alternating deep reeds on the rim catch the light.
    for i in range(3):
        _sweep(s, [(7, 19-i*13, 7), (-14+i*7, 12-i*18, 7), (-51+i*14, -4-i*21, .6)], -4+i)
    petal(s, ellipse(0, 0, 33, 33, 24), lambda a, b: (15+a, 12+b),
          [(.92, -10), (1, -6), (1, 1), (.89, 6), (.77, 6), (.71, 4)],
          [GOLD, STEEL, GOLD, GOLD, STEEL])
    for i in range(12):
        a = i*pi/6
        s.jewel(15+27*cos(a), 12+27*sin(a), 5, 2.5, 2.5, SILVER, 4)
    crown = [(-5, 21), (6, 15), (15, 29), (24, 15), (35, 21), (28, 2), (2, 2)]
    s.plate(crown, GOLD, 3, 10, 1.5, SILVER)
    s.jewel(15, 13, 9, 6, 9, GEM, 4)
    s.tube([(4, -2, 6), (26, -2, 6)], GOLD, 2.1)


def health_shot(s):
    # A returning, hooked stream of life feeds the heart.
    petal(s, heart_outline(), lambda x, y: (-6+x*.73, 7+y*.73),
          [(.9, -9), (1, -3), (.88, 1), (.67, 6), (.34, 9)], [STEEL, GOLD, GEM, GEM])
    cross = [(-6, 16), (6, 16), (6, 6), (16, 6), (16, -6), (6, -6), (6, -16),
             (-6, -16), (-6, -6), (-16, -6), (-16, 6), (-6, 6)]
    s.plate([(x-6, y+1) for x, y in cross], SILVER, 5, 13, 1.5, GOLD)
    _sweep(s, [(-46, -17, .5), (-36, -32, 3), (-17, -43, 5), (7, -45, 6),
               (30, -35, 7), (41, -16, 7), (42, 8, 5)], -1)
    _point(s, (48, -11), (33, 34), 28, 13, 2, GOLD)


def homing_bolts(s):
    # A sharp course reversal back into a small offset sight.
    _sweep(s, [(-50, -31, .5), (-23, -40, 4), (6, -41, 6), (30, -30, 8),
               (42, -10, 8), (40, 10, 7), (26, 23, 6), (10, 25, 5)], -2)
    _point(s, (40, 25), (-11, 23), 30, 16, 3)
    s.ring(-25, 23, -1, 19, 3.8, GOLD, 20)
    s.jewel(-25, 23, 0, 9, 9)
    for i in (1, 2, 3):
        a = i*pi/2
        p = _axis((-25+cos(a), 23+sin(a)), (-25, 23))
        s.cut([p(11), p(19, 5), p(28), p(19, -5)], SILVER, -4, 2, (*p(20), 8))


def sticky_charge(s):
    # Blood Charge: a planted, barbed capsule with a short live fuse.
    _flask(s, [(-45, 12), (-37, 28), (-15, 36), (1, 34), (16, 22), (19, 12), (28, 12)],
           [GOLD, SILVER, SILVER, STEEL, GOLD, GOLD])
    for k in (-1, 1):
        _sweep(s, [(k*18, 13, 4), (k*30, -8, 6), (k*34, -26, 6), (k*29, -49, .55)], 2, GOLD)
        s.cut([(k*29, -26), (k*47, -32), (k*31, -12)], SILVER, -7, 1, (k*36, -23, 6))
    s.tube([(0, 25, -3), (0, 34, -3), (6, 40, -3), (16, 41, -3), (24, 36, -3)], GOLD, 3.3)
    _star(s, 25, 36, 17, 2, SILVER, 6)
    s.jewel(25, 36, 6, 6, 6)
    petal(s, ellipse(0, -12, 23, 24, 16), lambda a, b: (a, b),
          [(.86, 3), (1, 7), (.88, 10)], [GOLD, STEEL])
    _drop(s, 0, -18, 14, 10)


def split_shot(s):
    # A single fletched tail bifurcates into two curving branches.
    s.tube([(0, -48, -1), (0, -35, -1), (0, -5, -1)], GOLD, [4, 6, 5])
    for k in (-1, 1):
        _sweep(s, [(0, -33, 3), (k*10, -39, 6), (k*16, -51, .6)], 0)
        _sweep(s, [(0, -18, 6), (k*7, -4, 8), (k*21, 7, 7), (k*32, 20, 6), (k*35, 32, 4)], -2)
        _point(s, (k*27, 8), (k*42, 47), 33, 15, 1, GOLD if k < 0 else SILVER)
    s.jewel(0, -12, 4, 10, 15, GEM, 6)


def splash_shot(s):
    # A falling pearl and the raised lip of its liquid impact crater.
    s.tube([(x, y, -3-7*sin(tau*i/24)) for i, (x, y) in enumerate(ellipse(0, -29, 44, 14, 24))],
           GOLD, 3.8, 6, loop=True)
    for k in (-1, 1):
        _sweep(s, [(0, -28, 6), (k*16, -20, 10), (k*27, 0, 9),
                   (k*38, 9, 5), (k*51, 5, .5)], 0)
        _sweep(s, [(0, -31, 5), (k*18, -32, 7), (k*33, -19, 6), (k*48, -14, .5)], 4, GEM)
        _drop(s, k*31, 25, 6, 1, lean=k*.35)
    _drop(s, 0, 15, 16, 0)
    _star(s, 0, -23, 18, 8)
    s.jewel(0, -23, 12, 6, 6)


def spike_strike(s):
    # Long thorns tear through a broken crust, rather than radiating in air.
    for k in (-1, 1):
        _sweep(s, [(k*6, -36, 9), (k*22, -20, 12), (k*30, 5, 8), (k*45, 29, .45)], -4)
        s.cut([(k*13, -28), (k*30, -17), (k*50, -24), (k*37, -38), (k*24, -39)],
              STEEL, -7, 1, (k*32, -27, 9))
        s.cut([(k*34, -12), (k*47, 1), (k*48, -10)], GOLD, -3, 0, (k*43, -7, 5))
    s.cut([(0, 54), (15, -12), (0, -46), (-15, -12)], SILVER, -9, 3, (0, -8, 15))
    s.jewel(0, -15, 12, 8, 19, GEM, 6)
    for k in (-1, 1):
        _sweep(s, [(k*11, -36, 4), (k*16, -26, 5), (k*26, -12, .5)], 8, GOLD)
        s.jewel(k*32, -27, 7, 5.5, 4.5, GEM, 4)
        _sweep(s, [(k*13, -25, 3), (k*21, -7, 5), (k*22, 9, 4), (k*18, 25, .55)], 3, GOLD)


def double_tap(s):
    # The echo is a complete second shot, not a branch or a smaller dart.
    _dart(s, (-42, -21), (23, 48), 35, 16, -3)
    _dart(s, (-19, -45), (46, 24), 35, 16, 3)
    for i in range(2):
        x, y = -24-10*i, 26-10*i
        s.cut([(x-14, y-2), (x+5, y+7), (x+2, y-12), (x-2, y-1)], GOLD, -6, 0, (x, y+2, 6))


RECIPES = {
    'broadhead': broadhead, 'steady_draw': steady_draw, 'big_shot': big_shot,
    'blind_fire': blind_fire, 'wind_up': wind_up, 'streak': streak,
    'ricochet': ricochet, 'fast_shot': fast_shot, 'rapid_fire': rapid_fire,
    'heavy_caliber': heavy_caliber, 'bleed_shot': bleed_shot, 'burn_shot': burn_shot,
    'chill_shot': chill_shot, 'venom_oil': venom_oil, 'storm_shot': storm_shot,
    'hex_shot': hex_shot, 'dagger_arc': dagger_arc, 'arrow_nova': arrow_nova,
    'aura_shot': aura_shot, 'chain_lightning': chain_lightning, 'scatter_shot': scatter_shot,
    'piercing_wave': piercing_wave, 'mace_shot': mace_shot, 'money_shot': money_shot,
    'health_shot': health_shot, 'homing_bolts': homing_bolts, 'sticky_charge': sticky_charge,
    'split_shot': split_shot, 'splash_shot': splash_shot, 'spike_strike': spike_strike,
    'double_tap': double_tap,
}

TINTS = {
    'broadhead': 'ff9138', 'steady_draw': '67efac', 'big_shot': 'ffbd45',
    'blind_fire': 'e399ff', 'wind_up': 'ffae33', 'streak': 'ff5728',
    'ricochet': '56dfff', 'fast_shot': '7ceaff', 'rapid_fire': 'ff3a26',
    'heavy_caliber': 'ff8733', 'bleed_shot': 'ff183d', 'burn_shot': 'ff5c13',
    'chill_shot': '66eaff', 'venom_oil': '96f729', 'storm_shot': '70b9ff',
    'hex_shot': 'cb65ff', 'dagger_arc': 'ff7835', 'arrow_nova': 'a5ed49',
    'aura_shot': 'c17fff', 'chain_lightning': 'ff214e', 'scatter_shot': '5effc4',
    'piercing_wave': '40dcff', 'mace_shot': 'ff8040', 'money_shot': 'ffd036',
    'health_shot': 'fc335a', 'homing_bolts': '4fffc1', 'sticky_charge': 'ff1731',
    'split_shot': '93a1ff', 'splash_shot': '3fbaff', 'spike_strike': 'c3ef54',
    'double_tap': 'ffe058',
}
