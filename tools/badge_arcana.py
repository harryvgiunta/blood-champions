"""Spell, counter, movement and medicine castings in portal_metalwork coordinates."""
from math import cos, radians, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_relics import _pose
from portal_rewards import blade


def _repousse(s, outline, centre, back, front, metal=SILVER, rim=GOLD):
    """Turn a lip over a dark foot and swell the central field towards the light."""
    x, y = centre
    s.loft([[(x + k*(a-x), y + k*(b-y), back + t*(front-back)) for a, b in outline]
            for k, t in ((.94, 0), (1, .22), (.96, .46), (.81, .62), (.55, .9), (.26, 1))],
           metal, [STEEL, rim, rim, metal, metal])


def _point(s, a, b, width, z, metal=SILVER, shoulder=.32, height=6):
    """Four faces of a lozenge, its high arris running from shoulder to tip."""
    dx, dy = b[0]-a[0], b[1]-a[1]
    k = width / (dx*dx + dy*dy)**.5
    x, y = a[0]+dx*shoulder, a[1]+dy*shoulder
    s.cut([a, (x-k*dy, y+k*dx), b, (x+k*dy, y-k*dx)], metal, z-3, z,
          (x, y, z+height), STEEL if metal == GOLD else GOLD)


def _flash(s, x, y, z, w, h, metal=SILVER):
    s.cut([(x+w, y), (x+.24*w, y+.23*h), (x, y+h), (x-.24*w, y+.23*h),
           (x-w, y), (x-.24*w, y-.23*h), (x, y-h), (x+.24*w, y-.23*h)],
          metal, z-2, z, (x, y, z+4))


def _orbit(s, x, y, z, rx, ry, wire, metal=GOLD, lift=0, n=28):
    # The bottom of a tilted hoop sweeps forward, clear of the central figure.
    s.tube([(a, b, z-lift*(b-y)/ry) for a, b in ellipse(x, y, rx, ry, n)],
           metal, wire, sides=6, loop=True)


def _curl(s, x, y, z, r, start, end, width, metal, steps=10):
    path = []
    for i in range(steps+1):
        t = i/steps
        a = radians(start + t*(end-start))
        w = .54 + width*sin(t*tau/2)**.8
        path.append((x+r*cos(a), y+r*sin(a), z, w, w*.63))
    blade(s, path, metal)


def _charge(s):
    # Lowered brow, streaming headband, high leading shoulder and kicked-up grit.
    for i, y in enumerate((25, 12)):
        blade(s, [(13, y-1, -5, 4, 3), (-4, y+6, -3, 7, 4), (-21, y, -4, 6, 3),
                  (-35, y+2, -3, 4, 2), (-48+i*9, y+10, -4, .5, .7)], GEM if not i else GOLD)
    s.plate([(-17, -13), (2, 17), (25, 9), (15, -21), (-6, -32)], STEEL, -9, -1, 2, GOLD)
    _repousse(s, [(0, 17), (7, 33), (24, 40), (38, 36), (45, 26), (42, 15),
                  (47, 6), (42, 5), (38, -5), (32, -12), (13, -4)], (25, 17), -6, 6)
    blade(s, [(1, 20, 2, 4, 3), (14, 28, 5, 6, 4), (30, 29, 6, 5, 4), (46, 22, 3, 3, 2)], GEM)
    s.cut([(21, 21), (43, 18), (39, 11), (33, 12)], STEEL, 3, 6, (34, 16, 9))
    s.jewel(37, 15, 8, 4, 2.2, GEM, 4)
    _repousse(s, [(-36, -10), (-21, 5), (-5, 10), (13, 6), (26, -10), (29, -24),
                  (11, -36), (-12, -39), (-6, -28)], (1, -14), -6, 11)
    blade(s, [(-45, -8, 3, .6, 1), (-14, -9, 10, 5, 3), (9, -14, 11, 7, 4),
              (23, -23, 8, .5, .6)], GOLD)
    for x, y, r in [(-44, -21, 5), (-29, -24, 7), (-36, -36, 3.5)]:
        s.jewel(x, y, -3, r*1.28, r, SILVER, 5)


def _dash(s):
    # The winged boot leaves its takeoff hoop behind.
    _orbit(s, -30, -10, -4, 11, 34, 2.6, GOLD, 3, 24)
    for i in range(3):
        y = 11-13*i
        _point(s, (-51+6*i, y), (12, y-4), 3.3, -4, GEM, .68, 3)
    boot = [(-17, 26), (10, 22), (9, 1), (20, -10), (39, -13), (49, -22),
            (45, -31), (21, -34), (-4, -26), (-20, -25), (-23, -14), (-13, -3)]
    s.plate(boot, SILVER, -5, 5, 2.8, GOLD)
    blade(s, [(-23, -24, 4, 3, 2), (-6, -25, 6, 4, 3), (21, -33, 6, 4, 3),
              (41, -32, 5, 4, 3), (50, -25, 4, 1, 1)], STEEL)
    for i in range(3):
        blade(s, [(1, -6, 7+i, 4, 2), (-9, 8-i*6, 9+i, 7, 5),
                  (-22-i*3, 17-i*9, 8+i, 6, 4), (-32-i*6, 41-i*14, 6, .5, .7)], SILVER)
    s.jewel(0, -6, 10, 10, 10)
    _point(s, (4, 4), (24, -15), 4, 6, GOLD, .45, 3)
    _pose(s, 0, 10)


def _shield_bash(s):
    # Legacy shield_bash is Headbutt. A sallet driven brow-first into the flash.
    _repousse(s, [(-39, -17), (-36, 10), (-26, 26), (-9, 34), (8, 32), (23, 21),
                  (28, 4), (14, -32), (-4, -41), (-24, -27)], (-6, 3), -10, 6, STEEL)
    blade(s, [(17, 24, -3, 3, 3), (-5, 37, -1, 8, 5), (-26, 39, -2, 9, 6),
              (-41, 31, -5, 6, 4), (-52, 13, -6, .6, .7)], GEM)
    _repousse(s, [(-43, -9), (-34, 15), (-21, 28), (-5, 33), (12, 29),
                  (27, 15), (30, 7), (6, 9), (-19, -4)], (-7, 17), -3, 11)
    s.plate([(-19, 6), (8, 11), (33, 9), (28, 1), (5, 2), (-9, -10)], GOLD, 4, 12, 2, SILVER)
    s.cut([(-10, -8), (5, -4), (30, -7), (19, -36), (6, -44), (-10, -27)],
          SILVER, 1, 6, (12, -15, 15))
    for i in range(3):
        x = 2+6*i
        _point(s, (x, -12), (x-2, -29+i*2), 1.9, 13, STEEL, .4, 1)
    s.jewel(-14, 1, 10, 7, 7)
    _flash(s, 34, 13, 10, 18, 25, GEM)
    _point(s, (33, 21), (48, 36), 3, 5, GOLD)
    _point(s, (35, 4), (48, -11), 3, 5, GOLD)
    _pose(s, 0, -12)


def _buckler(s, x, y, rx, ry, field):
    _repousse(s, ellipse(x, y, rx, ry), (x, y), -10, 3, field, SILVER)
    _orbit(s, x, y, -1, .82*rx, .82*ry, 2, GOLD, n=24)
    s.jewel(x, y, 2, rx*.5, ry*.5, GEM, 10)
    for a in range(0, 360, 90):
        s.jewel(x+.77*rx*cos(radians(a)), y+.77*ry*sin(radians(a)), 0, 3.2, 3.2, SILVER, 6)


def _shield_shove(s):
    # A short, blunt push: the swelling boss continues into a broad arrow.
    _buckler(s, -14, 0, 32, 41, STEEL)
    for y in (-13, 13):
        _point(s, (-52, y), (-28, y), 3.5, 3, SILVER, .77, 2)
    s.plate([(-5, 9), (17, 9), (13, 26), (46, 0), (13, -26), (17, -9), (-5, -9)],
            SILVER, 4, 11, 2.4, GOLD)
    s.cut([(14, 23), (45, 0), (14, -23), (22, 0)], SILVER, 10, 11.5, (28, 0, 17))
    _curl(s, 4, 0, -3, 47, -49, 49, 4.6, GEM)


def _kite(s, x, y, w, h, field):
    outline = [(0, 1), (.54, .78), (1, .71), (.91, -.04), (.68, -.5), (0, -1),
               (-.68, -.5), (-.91, -.04), (-1, .71), (-.54, .78)]
    _repousse(s, [(x+a*w, y+b*h) for a, b in outline], (x, y), -8, 4, field, SILVER)
    _point(s, (x, y+.93*h), (x, y-.9*h), .28*w, 4, GOLD, .41, 5)


def _shield_charge(s):
    # Separate beats of the double hit, one shield overtaking the other.
    for i, (x, y) in enumerate(((-14, 8), (20, -7))):
        start = len(s.bm.verts)
        _kite(s, 0, 0, 26, 35, STEEL if not i else SILVER)
        for j in range(3):
            yy = 17-j*12
            _point(s, (-42+j*6, yy-8), (12, yy), 5, 5, GOLD if j != 1 else GEM, .73, 3)
        blade(s, [(-6, 32, 2, .7, 1), (12, 25, 3, 4, 3), (24, 22, 2, 5, 4),
                  (24, 4, 2, 4, 4), (18, -14, 2, 4, 3), (0, -34, 2, .7, 1)], SILVER)
        s.jewel(6, 3, 7, 10, 13, GEM, 6)
        _pose(s, start, -18, x, y, i*11-6, .78)
    for i in range(2):
        _point(s, (23+11*i, 18), (39+11*i, 30-i*5), 3.4, 3, GOLD)


def _shield_slam(s):
    _orbit(s, 0, -30, -4, 47, 14, 3.6, SILVER, 10)
    _orbit(s, 0, -30, -2, 31, 8, 2.2, GEM, 7, 20)
    for side in (-1, 1):
        for x, y, w in [(49, 3, 5), (36, 18, 4), (51, -13, 3)]:
            _point(s, (side*19, -29), (side*x, y), w, -2, GOLD if x == 36 else SILVER, .6)
    _repousse(s, [(-25, 36), (0, 45), (25, 36), (24, -18), (0, -34), (-24, -18)],
              (0, 8), -8, 5, STEEL, SILVER)
    s.plate([(-8, 32), (8, 32), (8, 5), (20, 10), (0, -28), (-20, 10), (-8, 5)],
            SILVER, 4, 11, 2.3, GOLD)
    _point(s, (0, 32), (0, -23), 7, 11, GEM, .48)
    _flash(s, 0, -31, 9, 26, 14)


def _rebuke(s):
    # Edge on, striking the attacker: a high silver lip and a crown of stun stars.
    _buckler(s, -16, 0, 21, 43, STEEL)
    _curl(s, -69, 0, 6, 73, -35, 35, 7, SILVER, 12)
    for x, y in [(46, 25), (53, 3), (41, -25), (24, -41)]:
        _point(s, (6, 1), (x, y), 5, 3, GOLD if y > 0 else SILVER)
    _flash(s, 10, 3, 9, 23, 27, GEM)
    _flash(s, 22, 32, 6, 11, 15)
    _flash(s, -7, 46, 2, 8, 10, GOLD)
    _pose(s, 0, 22)


def _rim_hook(s):
    _buckler(s, -17, -12, 29, 31, STEEL)
    # The near edge swells into a returning barb; leave the throat open.
    blade(s, [(-35, -37, 1, 3, 2), (-15, -44, 3, 6, 4), (10, -40, 5, 9, 6),
              (29, -24, 4, 10, 8), (37, 0, 3, 10, 7), (33, 22, 4, 9, 6),
              (21, 35, 5, 8, 6), (5, 37, 4, 7, 5), (-8, 29, 4, 4, 3), (-14, 17, 4, .6, .7)], SILVER)
    s.cut([(-16, 13), (-6, 35), (7, 37), (14, 22), (2, 25)], GOLD, 1, 6, (0, 29, 12))
    _curl(s, 11, 10, -6, 40, -31, 119, 3.3, GEM)
    _flash(s, 34, 28, 9, 10, 14)


def _tidegate(s):
    _kite(s, -10, 10, 28, 36, STEEL)
    s.jewel(-10, 17, 7, 10, 13, GEM, 6)
    # A deep breaker sweeping underneath the gate and curling back over its face.
    blade(s, [(-53, -9, 5, .6, .8), (-29, -24, 6, 10, 6), (0, -32, 8, 13, 8),
              (24, -26, 7, 15, 8), (37, -6, 6, 13, 8), (37, 13, 6, 10, 7),
              (26, 26, 6, 9, 6), (10, 29, 6, 6, 5), (1, 22, 5, .6, .7)], GEM)
    blade(s, [(-49, -30, 4, .5, .6), (-19, -42, 7, 5, 3), (10, -42, 6, 6, 4),
              (35, -31, 5, 4, 3), (51, -9, 5, .5, .7)], SILVER)
    _curl(s, 17, 10, 11, 13, -28, 191, 5, SILVER)
    for x, y, r in [(40, 33, 5), (22, 42, 4), (48, 22, 3)]:
        s.jewel(x, y, 3, r, r*1.2, SILVER, 6)


def _cinder_guard(s):
    _kite(s, 0, 0, 24, 30, STEEL)
    _point(s, (-23, 9), (23, 9), 6, 5, SILVER, .5)
    s.jewel(0, 8, 8, 9, 11, GEM, 6)
    _orbit(s, 0, 0, -4, 35, 35, 4, GOLD)
    for i in range(7):
        start = len(s.bm.verts)
        blade(s, [(-17, 31, -2, 2, 2), (-6, 38, 0, 6, 5), (5, 39, 2, 8, 5),
                  (14, 41, 1, 5, 4), (21, 49, 0, .5, .6)], GEM)
        _point(s, (-5, 40), (2, 51), 3.5, 2, SILVER, .34, 4)
        _pose(s, start, i*360/7)


def _focus(s):
    # Five converging rays and a watchful eye, with a separate pupil and catchlight.
    for i in range(-2, 3):
        start = len(s.bm.verts)
        _point(s, (0, 21), (0, 48-abs(i)*3), 5, -4, GOLD if i else GEM, .52)
        _pose(s, start, i*27)
    lens = [(-48, 0), (-29, 16), (-11, 23), (10, 23), (29, 16), (48, 0),
            (29, -16), (11, -23), (-11, -23), (-29, -16)]
    _repousse(s, lens, (0, 0), -8, 3, STEEL)
    for side in (-1, 1):
        blade(s, [(-50, 0, 1, 1, 1), (-28, side*17, 3, 5, 4), (0, side*24, 3, 6, 4),
                  (28, side*17, 3, 5, 4), (50, 0, 1, 1, 1)], SILVER)
    s.jewel(0, 0, 2, 19, 20, GEM, 12)
    _point(s, (0, -14), (0, 14), 7, 16, STEEL, .5, 3)
    _flash(s, -7, 7, 18, 5, 6)
    _curl(s, 0, 10, -5, 44, 211, 329, 3, GOLD)
    s.jewel(0, -35, -1, 7, 11, GEM, 4)


def _energy_shield(s):
    # A voltaic shell. The lateral orbit crosses in front below the bolt.
    _repousse(s, ellipse(0, 0, 35, 41), (0, 0), -9, 4, STEEL, GEM)
    _orbit(s, 0, 0, -2, 36, 42, 3, SILVER)
    start = len(s.bm.verts)
    _orbit(s, 0, 0, 0, 51, 22, 3, GEM, 12)
    _pose(s, start, 23)
    s.plate([(2, 38), (24, 38), (4, 8), (23, 10), (-12, -40), (-5, -6), (-24, -10)],
            SILVER, 5, 12, 2, GOLD)
    s.cut([(3, 36), (21, 36), (2, 6), (-20, -7)], GEM, 11, 12.5, (2, 20, 17))
    s.cut([(-18, -7), (1, 5), (21, 8), (-10, -35), (-3, -4)], SILVER, 11, 13, (2, -1, 19))
    for side in (-1, 1):
        _flash(s, side*43, side*20, 2, 8, 14)


def _stone_skin(s):
    # Basalt cuirass on a bare torso, broken into scutes by deep, irregular seams.
    body = [(-14, 44), (14, 44), (16, 33), (44, 23), (49, 0), (34, -12),
            (23, -42), (0, -49), (-23, -42), (-34, -12), (-49, 0), (-44, 23), (-16, 33)]
    _repousse(s, body, (0, 0), -10, 3, STEEL, STEEL)
    for side in (-1, 1):
        plates = [([(26, 27), (43, 23), (50, 9), (47, -6), (35, 2), (32, 16)], (39, 13)),
                  ([(2, 12), (17, 24), (29, 17), (34, -1), (13, -8), (3, -3)], (17, 8)),
                  ([(3, -7), (15, -11), (31, -6), (25, -23), (6, -26)], (14, -17)),
                  ([(2, -29), (24, -26), (20, -41), (3, -46)], (12, -35))]
        for outline, (x, y) in plates:
            s.cut([(side*a, b) for a, b in outline], SILVER, -2, 5, (side*x, y, 13), STEEL)
        # A jagged shoulder cap with a polished facet catching the collar light.
        _repousse(s, [(side*a, b) for a, b in ((13, 30), (26, 34), (44, 24), (50, 12),
                                             (37, 16), (26, 25), (18, 22))],
                  (side*25, 29), -5, 9, SILVER, STEEL)
        s.tube([(side*15, 40, 0), (side*18, 30, 4), (side*9, 17, 10), (0, 10, 11)], GOLD, 2)
        s.jewel(side*13, 23, 8, 4, 4, GOLD, 6)
    s.jewel(0, 11, 10, 9, 13, GEM, 6)


def _cross(s, x, y, z, size, metal):
    arm = [(-1, 3), (1, 3), (1, 1), (3, 1), (3, -1), (1, -1),
           (1, -3), (-1, -3), (-1, -1), (-3, -1), (-3, 1), (-1, 1)]
    s.plate([(x+a*size, y+b*size) for a, b in arm], metal, z, z+6, 1.6, GOLD)


def _bandage(s):
    # Overlapping turns on a foreshortened roll, the free end folding out under it.
    tail = [(-23, -4), (9, -5), (24, -20), (39, -18), (51, -6), (48, -35),
            (36, -45), (19, -47), (2, -40), (-11, -26)]
    s.plate(tail, SILVER, -9, -2, 2, GOLD)
    _cross(s, 28, -33, -3, 3.5, GEM)
    for i in range(3):
        x, y = -28+13*i, -6+10*i
        s.loft([[(a, b, z) for a, b in ellipse(x+t, y+t*.76, r, r*1.36, 16)]
                for t, r, z in ((0, 21, -9+i*3), (9, 23, -4+i*3), (13, 22, i*3))],
               SILVER, [SILVER, GOLD])
    _repousse(s, ellipse(12, 25, 22, 30, 18), (12, 25), 5, 10, SILVER)
    s.jewel(12, 25, 10, 9, 13, STEEL, 10)
    s.tube([(12+(10+.6*i)*cos(i*.46), 25+(14+.8*i)*sin(i*.46), 10) for i in range(16)],
           GOLD, 1.45, sides=6)
    _pose(s, 0, -12)


def _healing_potion(s):
    # Turn the bottle in the round. A recessed neck separates the cork from the meniscus.
    profile = [(-44, 16), (-41, 24), (-31, 33), (-17, 37), (1, 35), (10, 29),
               (19, 15), (27, 14), (29, 21), (37, 21), (39, 14), (48, 16), (51, 14)]
    s.loft([[(x, y, z) for x, z in ellipse(0, 0, r, r*.36, 16)] for y, r in profile], GOLD,
           [GOLD, GEM, GEM, GEM, SILVER, SILVER, STEEL, GOLD, SILVER, GOLD, GOLD, SILVER])
    _cross(s, 0, -16, 11, 5.7, SILVER)
    _flash(s, -31, 19, 5, 12, 16)
    for x, y, r in [(31, 31, 5), (39, 45, 3), (-24, -26, 3.5)]:
        s.jewel(x, y, 9, r, r, SILVER, 6)
    _pose(s, 0, -13)


def _fireball(s):
    # A molten globe thrown down and right; distinct high and low tongues.
    blade(s, [(32, 0, -5, 10, 6), (16, 13, -4, 18, 8), (-8, 18, -5, 15, 8),
              (-29, 30, -6, 10, 5), (-35, 49, -7, .6, .7)], GEM)
    blade(s, [(6, -28, -2, 9, 6), (-14, -21, 1, 13, 7), (-27, -6, 0, 10, 6),
              (-33, 9, 0, 7, 4), (-50, 18, -2, .5, .7)], GOLD)
    blade(s, [(29, 1, 1, 7, 4), (20, 22, 0, 9, 5), (1, 32, -1, 6, 4),
              (-6, 46, -3, .5, .6)], SILVER)
    _repousse(s, ellipse(14, -14, 32, 32, 20), (14, -14), -6, 13, GEM)
    _curl(s, 13, -13, 8, 24, -107, 82, 5, SILVER)
    blade(s, [(20, -22, 12, .6, .8), (8, -18, 14, 6, 4), (1, -4, 11, 7, 4),
              (-17, 11, 7, .6, .8)], GOLD)
    for x, y, r in [(-38, -21, 5), (-20, -38, 4), (38, 25, 4)]:
        _point(s, (x-5, y+8), (x+5, y-6), r, 0, GEM, .64)


def _cinder_lance(s):
    # The point is one long incandescent coal. Wakes curl away from its flanks.
    _point(s, (0, -50), (0, 63), 18, -2, SILVER, .52, 11)
    _point(s, (0, -43), (0, 52), 11, 6, GEM, .48, 9)
    for side in (-1, 1):
        blade(s, [(side*6, 28, 0, .6, 1), (side*14, 5, 2, 5, 3), (side*23, -11, 3, 7, 5),
                  (side*24, -27, 2, 5, 3), (side*18, -39, 1, .5, .7)], GOLD)
        blade(s, [(side*9, 4, 8, 3, 2), (side*13, -16, 7, 7, 4),
                  (side*7, -36, 6, 4, 3), (side*12, -56, 2, .7, .8)], GEM)
        blade(s, [(side*23, 24, -2, .5, .6), (side*26, 9, -1, 3, 2),
                  (side*32, -1, 0, 4, 3), (side*32, -16, -1, .5, .6)], SILVER)
        s.jewel(side*21, -47, 0, 3, 5, GEM, 5)
    _pose(s, 0, -43)


def _fire_ray(s):
    # Parallel, unbroken rails between the focus and the sustained contact flare.
    for side in (-1, 1):
        x = side*10
        s.tube([(x, -43, 0), (x, -32, 1), (x, 34, 1), (x, 48, 0)], GOLD, [.6, 3, 3, .6])
        for y in (-15, 5, 25):
            _point(s, (side*14, y-10), (side*19, y+4), 2.6, -2, GEM, .7, 3)
    s.tube([(0, -46, 1), (0, -30, 1), (0, 38, 1), (0, 51, 1)], GEM, [4, 8, 8, 5], 10)
    _point(s, (0, -37), (0, 48), 3, 9, SILVER, .55, 3)
    _orbit(s, 0, -28, 0, 23, 10, 3.8, SILVER, 11, 20)
    s.jewel(0, -44, 4, 12, 15, GEM, 6)
    for i in range(7):
        start = len(s.bm.verts)
        _point(s, (0, 4), (0, 21+i%2*8), 4.5, 1, GOLD if i%2 else SILVER, .39)
        _pose(s, start, (i-3)*38, 0, 39)
    _flash(s, 0, 39, 10, 19, 20)
    _pose(s, 0, -49)


def _ember_ward(s):
    # A votive flame sheltered between upturned, silver leaves.
    for side in (-1, 1):
        blade(s, [(0, -36, 3, 6, 4), (side*23, -28, 3, 10, 6), (side*36, -11, 2, 9, 5),
                  (side*39, 10, 0, 5, 3), (side*34, 31, -2, .5, .7)], SILVER)
        blade(s, [(side*6, -39, -3, 3, 2), (side*28, -35, -3, 6, 4),
                  (side*45, -22, -5, 4, 3), (side*51, -7, -6, .6, .8)], GOLD)
    blade(s, [(6, -26, 0, 5, 3), (-6, -13, 0, 16, 8), (-9, 5, 0, 15, 9),
              (1, 27, -1, 10, 6), (-3, 51, -3, .6, .8)], GEM)
    blade(s, [(0, -24, 5, 3, 3), (13, -10, 5, 12, 6), (18, 8, 3, 9, 5),
              (13, 28, 2, .5, .7)], GEM)
    _point(s, (0, -26), (1, 14), 9, 10, GOLD, .34)
    s.jewel(0, -35, 6, 12, 15, GEM, 6)


def _level_up_skill(s):
    # Rising torch: the retired Ember starter's original casting and portrait.
    s.tube([(0, -63, 0), (0, -53, 0), (0, -8, 0), (0, 11, 0)], SILVER, [4, 8, 7, 10], 10)
    for y in (-50, -38, -26, -9):
        s.tube([(0, y-2, 0), (0, y+2, 0)], GOLD, 9 if y < -10 else 12, 10)
    for side in (-1, 1):
        blade(s, [(0, -9, 2, 7, 5), (side*15, 2, 2, 8, 5), (side*22, 17, 3, 6, 4),
                  (side*21, 36, 2, .6, .7)], SILVER)
    s.jewel(0, 17, -1, 16, 25, GEM, 6)
    blade(s, [(8, -17, 9, .5, .7), (-4, -1, 11, 6, 4), (-27, 11, 7, 7, 4),
              (-34, 25, 6, 6, 4), (-30, 45, 4, .5, .6)], GEM)
    blade(s, [(1, 14, 10, 4, 3), (-3, 31, 9, 8, 6), (-15, 42, 6, 6, 3),
              (-18, 57, 3, .6, .7)], GOLD)
    _flash(s, 18, 37, 9, 20, 22)
    _point(s, (26, 25), (43, 12), 4, 4, GEM)
    _pose(s, 0, -34)


def _sun_cinder(s):
    # Alternating crooked and straight rays; the long opposed pair marks the pierce.
    for i in range(6):
        start = len(s.bm.verts)
        _point(s, (0, 17), (0, 55 if i%3 == 0 else 45), 7, -2, SILVER, .44)
        blade(s, [(7, 17, -2, 4, 3), (14, 27, 0, 7, 4), (24, 32, -1, 5, 4),
                  (27, 41, -1, .5, .7)], GOLD)
        _pose(s, start, i*60-32)
    _repousse(s, ellipse(0, 0, 27, 27, 18), (0, 0), -6, 9, GEM)
    s.ring(0, 0, 4, 24, 3.4, SILVER, 24)
    _flash(s, 0, 0, 10, 14, 19, GOLD)
    s.jewel(0, 0, 12, 7, 8, SILVER, 6)


def _bone_spear(s):
    # A double knuckle, waisted ivory shaft and vertebral spines below the head.
    s.tube([(0, -47, 0), (0, -34, 0), (0, -20, 0), (0, 1, 0), (0, 16, 0)],
           SILVER, [12, 8, 6, 8, 11], 10)
    for side in (-1, 1):
        x = side*9
        _repousse(s, ellipse(x, -48, 10, 11, 10), (x, -48), -7, 9)
        for i in range(3):
            y = 6-i*12
            blade(s, [(0, y, 5, 6, 3), (side*11, y-3, 5, 5, 4),
                      (side*(23-i*3), y-14, 2, .5, .7)], SILVER)
    s.cut([(0, 66), (20, 8), (0, 14), (-20, 8)], SILVER, -6, 3, (0, 29, 15))
    s.jewel(0, 10, 7, 10, 17, GEM, 6)
    _pose(s, 0, -38)


def _grave_bloom(s):
    # Bony petals fracture and splay out around a death's head.
    for i in range(8):
        start = len(s.bm.verts)
        r = 51 if i%2 else 44
        _repousse(s, [(-5, 13), (-12, 29), (-8, r-1), (0, r-6), (8, r), (12, 29), (5, 13)],
                  (0, 27), -9, 2, SILVER if i%2 else GEM)
        _point(s, (0, 19), (0, r-8), 3, 2, GOLD, .47, 3)
        _pose(s, start, i*45)
    skull = [(-23, -6), (-25, 8), (-19, 19), (-9, 24), (9, 24), (19, 19),
             (25, 8), (23, -6), (13, -13), (11, -23), (-11, -23), (-13, -13)]
    _repousse(s, skull, (0, 5), 1, 11)
    for side in (-1, 1):
        s.jewel(side*11, 1, 10, 10, 9, STEEL, 7)
        s.jewel(side*10, 0, 16, 4, 4, GEM, 6)
        _point(s, (side*4, -14), (side*4, -24), 1.6, 10, STEEL, .54, 2)
    s.cut([(-5, -12), (0, -3), (5, -12)], STEEL, 8, 11, (0, -9, 14))


def _splinter_bolt(s):
    # A jagged, split heel emerging through a pair of punched holes.
    for y in (-20, 13):
        _orbit(s, 0, y, 0, 27, 12, 4, SILVER, 13, 22)
    s.plate([(-16, -56), (-12, 11), (6, 61), (13, -15), (6, -34), (3, -20), (-6, -46),
             (-9, -31)], GEM, -7, 3, 1.4, SILVER)
    _point(s, (-8, -39), (6, 59), 7, 3, SILVER, .56)
    for side in (-1, 1):
        _point(s, (side*24, -48), (side*17, -24), 5, 1, GEM, .67)
        _point(s, (side*21, 16), (side*27, 40), 5, 2, GOLD, .3)
    _pose(s, 0, -55)


def _orrery_seed(s):
    # Offset planetary tracks cradle the germinating seed. Drop one moon on each.
    for side in (-1, 1):
        start = len(s.bm.verts)
        _orbit(s, 0, 0, 0, 53, 23, 3.3, SILVER if side == 1 else GOLD, 14*side)
        s.jewel(45*side, 12, -7*side, 8, 8, GEM)
        _pose(s, start, 40*side)
    _repousse(s, [(0, 32), (17, 14), (22, -4), (17, -20), (5, -27), (-8, -26),
                  (-20, -17), (-22, 0), (-14, 16)], (0, -3), -8, 12, GEM)
    blade(s, [(-3, -21, 9, .6, .7), (5, -6, 12, 4, 3), (3, 11, 11, 4, 3),
              (-2, 29, 6, 2, 2), (-15, 41, 5, .6, .8)], GOLD)
    _point(s, (-2, 28), (13, 47), 6, 5, GEM, .53)
    _flash(s, 0, -42, 3, 8, 11)


def _thorn_lance(s):
    # Recurved thorns alternate down the stalk. Two unfurling leaves at the heel.
    blade(s, [(0, -57, -2, 3, 3), (-3, -35, 0, 8, 5), (3, -8, 1, 11, 6),
              (-1, 16, 1, 13, 8), (2, 36, 0, 9, 6), (8, 62, -1, .6, .8)], GEM)
    for i in range(4):
        side, y = (-1)**i, 32-14*i
        blade(s, [(0, y, 0, 6, 4), (side*13, y-13, 0, 9, 6),
                  (side*23, y-21, -2, 5, 4), (side*26, y-34, -3, .6, .7)], SILVER)
    for side in (-1, 1):
        blade(s, [(0, -49, 2, 2, 1), (side*15, -41, 3, 7, 5), (side*26, -29, 2, 8, 5),
                  (side*32, -11, 1, .5, .6)], GEM)
    _point(s, (2, 7), (8, 60), 5, 7, SILVER, .28)
    _pose(s, 0, -32)


def _sporeburst(s):
    # Split pod, three valves, and a spray of spore heads instead of hard rays.
    for i in range(7):
        start = len(s.bm.verts)
        r, w = [(40, 7), (45, 6), (37, 9), (46, 7), (40, 8), (43, 7), (38, 6)][i]
        s.tube([(0, 0, -2), (3, 23, -1), (0, r, 1)], GOLD, [5, 3, 1.5], 6)
        s.jewel(0, r, -1, w, w, GEM if i%2 == 0 else SILVER)
        s.jewel(10, r-10, 0, 3.5, 3.5, GEM, 6)
        _pose(s, start, (i-3)*29)
    s.jewel(0, 1, -4, 21, 20, GEM, 9)
    for side in (-1, 1):
        blade(s, [(0, -44, 0, 4, 3), (side*17, -34, 3, 10, 7), (side*27, -17, 4, 10, 8),
                  (side*41, -7, 1, .6, .7)], SILVER)
    _point(s, (0, -49), (0, -7), 13, 6, GOLD, .54, 8)
    _flash(s, 0, 3, 12, 14, 16)


def _frost_shard(s):
    # Broken prism with a long table and alternating polished fracture planes.
    outline = [(5, 59), (24, 9), (17, -29), (-6, -44), (-22, -18), (-19, 17)]
    s.loft([[(x*w, y*h, z) for x, y in outline] for w, h, z in
            ((.7, .8, -8), (1, 1, -1), (.87, .98, 4), (.4, .85, 11), (.24, .72, 14))],
           GEM, [STEEL, SILVER, GEM, SILVER])
    _point(s, (-4, -32), (5, 56), 5, 13, GEM, .36, 5)
    for side in (-1, 1):
        # Cleavage flakes and swept-back frost trails along the two long edges.
        blade(s, [(5, 58, 0, .5, .6), (side*12, 30, 4, 3, 2), (side*20, 9, 4, 4, 3),
                  (side*18, -16, 5, 4, 3), (-5, -44, 3, .6, .7)], SILVER)
        blade(s, [(side*25, 17, -3, .6, 1), (side*29, -5, -2, 7, 5),
                  (side*32, -19, -1, 5, 4), (side*39, -35, -3, .5, .6)], GEM)
        _point(s, (side*24, -54), (side*13, -31), 5, 0, SILVER, .66)
        _flash(s, side*29, 26+7*side, 2, 8, 11)
        s.jewel(side*38, 8, -2, 3.5, 5, GEM, 4)
    _pose(s, 0, -26)


def _winter_star(s):
    for i in range(6):
        start = len(s.bm.verts)
        _point(s, (0, 4), (0, 51), 8, 1, SILVER, .45, 7)
        for side in (-1, 1):
            _point(s, (0, 18), (side*13, 38), 4.8, 1, GEM, .54, 5)
        _point(s, (0, 12), (0, 46), 3, 7, GEM, .45, 3)
        s.jewel(15, 25, 2, 3.5, 4, SILVER, 4)
        _pose(s, start, i*60)
    _repousse(s, ellipse(0, 0, 22, 22, 6), (0, 0), -4, 8, STEEL)
    s.jewel(0, 0, 6, 17, 17, GEM, 6)
    _flash(s, 0, 0, 18, 8, 11)


def _blood_needle(s):
    # An elongated blood bead drawn into a lancet. Five tiny beads mark its path.
    _repousse(s, [(0, 12), (13, -13), (22, -29), (21, -43), (14, -54),
                  (0, -59), (-14, -54), (-21, -43), (-22, -29), (-13, -13)],
              (0, -32), -8, 10, GEM, SILVER)
    _curl(s, 0, -35, 9, 14, 100, 232, 3, SILVER, 8)
    _point(s, (0, -26), (0, 67), 8, 8, SILVER, .26, 8)
    _point(s, (0, -20), (0, 49), 3, 15, GEM, .3, 3)
    for side in (-1, 1):
        blade(s, [(0, -7, 4, 4, 3), (side*14, -6, 3, 5, 4),
                  (side*23, 2, 2, 3, 3), (side*26, 12, 1, .6, .7)], GOLD)
    for i in range(5):
        x, r = (-1)**i * (18-1.5*i), 5.6-.52*i
        s.jewel(x, 10+i*10, -1, r, r*1.27, GEM, 6)
    _pose(s, 0, -45)


RECIPES = {
    "charge": _charge,
    "fireball": _fireball,
    "shield_shove": _shield_shove,
    "focus": _focus,
    "bone_spear": _bone_spear,
    "shield_bash": _shield_bash,
    "shield_charge": _shield_charge,
    "shield_slam": _shield_slam,
    "dash": _dash,
    "energy_shield": _energy_shield,
    "cinder_lance": _cinder_lance,
    "fire_ray": _fire_ray,
    "grave_bloom": _grave_bloom,
    "ember_ward": _ember_ward,
    "rebuke": _rebuke,
    "stone_skin": _stone_skin,
    "bandage": _bandage,
    "healing_potion": _healing_potion,
    "splinter_bolt": _splinter_bolt,
    "rim_hook": _rim_hook,
    "orrery_seed": _orrery_seed,
    "tidegate": _tidegate,
    "level_up_skill": _level_up_skill,
    "thorn_lance": _thorn_lance,
    "sporeburst": _sporeburst,
    "frost_shard": _frost_shard,
    "winter_star": _winter_star,
    "sun_cinder": _sun_cinder,
    "blood_needle": _blood_needle,
    "cinder_guard": _cinder_guard,
}

TINTS = {
    "charge": "ff9d40",
    "fireball": "ff551c",
    "shield_shove": "53cbff",
    "focus": "62e7ff",
    "bone_spear": "af95ff",
    "shield_bash": "ff7238",
    "shield_charge": "54bbff",
    "shield_slam": "ffae42",
    "dash": "57ffe2",
    "energy_shield": "388aff",
    "cinder_lance": "ff4e17",
    "fire_ray": "ff721d",
    "grave_bloom": "9ce73c",
    "ember_ward": "ff692a",
    "rebuke": "ffb335",
    "stone_skin": "48dca5",
    "bandage": "ff3a49",
    "healing_potion": "ff2844",
    "splinter_bolt": "59edff",
    "rim_hook": "be81ff",
    "orrery_seed": "59ed93",
    "tidegate": "31caff",
    "level_up_skill": "ff5018",
    "thorn_lance": "83de32",
    "sporeburst": "a4ed44",
    "frost_shard": "36caff",
    "winter_star": "6fe9ff",
    "sun_cinder": "ff8521",
    "blood_needle": "fa143d",
    "cinder_guard": "ff4819",
}
