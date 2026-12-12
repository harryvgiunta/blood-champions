"""Cast technique badges. Coordinates follow portal_metalwork: right, up, relief."""
from math import atan2, cos, degrees, hypot, pi, radians, sin

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_relics import _pose


def _curve(path, steps):
    """Interpolate each span of a swept edge, including its rise and taper."""
    samples = []
    for i in range(len(path)-1):
        a, b = path[max(0, i-1)], path[i]
        c, d = path[i+1], path[min(i+2, len(path)-1)]
        samples.append(b)
        for j in range(1, steps):
            t = j / steps
            u = 1-t
            samples.append(tuple(p*u*u*(1+2*t) + q*t*t*(1+2*u)
                                 + .5*u*t*((q-lo)*u - (hi-p)*t)
                                 for lo, p, q, hi in zip(a, b, c, d)))
    samples.append(path[-1])
    return samples


def _rib(s, path, metal=SILVER, spine=GOLD, *, steps=1):
    """Fold a ribbon around a proud inlaid spine. Stations are x, y, depth, half-width."""
    # Keep some thickness even at a fine tip; flatten the very broad strokes.
    section = ((-1, 0), (-.78, .46), (-.105, 1), (.105, 1), (.78, .46), (1, 0),
               (.54, -.6), (-.54, -.6))
    finish = (SILVER, metal, spine, metal, SILVER, STEEL, STEEL, STEEL)
    if steps > 1:
        path = _curve(path, steps)
    last = None
    for i, (x, y, d, w) in enumerate(path):
        a, b = path[max(0, i-1)], path[min(len(path)-1, i+1)]
        dx, dy = b[0]-a[0], b[1]-a[1]
        k = w / hypot(dx, dy)
        h = min(8, .8 + .65*w)
        row = [s.bm.verts.new((x-dy*k*u, y+dx*k*u, d+h*v)) for u, v in section]
        if last is None:
            s.face(row[::-1], STEEL)
        else:
            for j, mat in enumerate(finish):
                k = (j+1) % len(section)
                s.face((last[j], last[k], row[k], row[j]), mat)
        last = row
    s.face(last, metal)


def _arc(s, x, y, rx, ry, start, end, d, width, metal=SILVER, n=16):
    path = []
    for i in range(n+1):
        t = i/n
        a = radians(start + (end-start)*t)
        path.append((x+rx*cos(a), y+ry*sin(a), d+4*t, .55+width*sin(t*pi)**.8))
    _rib(s, path, metal)


def _spark(s, x, y, d, w, h, metal=GEM):
    s.cut([(x, y+h), (x+w, y), (x, y-h), (x-w, y)], metal, d-2, d,
          (x-.14*w, y+.09*h, d+min(6, w)))


def _drop(s, x, y, d, r):
    shape = [(0, 2.5), (.96, .24), (.82, -.54), (0, -1), (-.82, -.54), (-.96, .24)]
    s.cut([(x+a*r, y+b*r) for a, b in shape], GEM, d-3, d, (x-.18*r, y, d+r*.84))
    s.jewel(x-.32*r, y+.23*r, d+.71*r, .17*r, .28*r, SILVER, 6)


def _flight(s, tail, tip, d, w, metal=SILVER, feather=True):
    """A tapered shaft and split swallowtail head, posed from nock to tip."""
    start = len(s.bm.verts)
    dx, dy = tip[0]-tail[0], tip[1]-tail[1]
    length = hypot(dx, dy)
    neck = length-min(.41*length, 2.55*w)
    s.tube([(0, 0, 0), (0, neck, 0), (0, neck+.5*w, 0)], GOLD, [.21*w, .29*w, .36*w])
    for side in (-1, 1):
        _rib(s, [(side*.94*w, neck-.38*w, 0, .5), (side*.44*w, neck+.35*w, 1, .52*w),
                 (side*.24*w, neck+(length-neck)*.61, 1, .28*w), (0, length, 0, .47)], metal, metal)
        if feather:
            f = min(neck*.43, 1.95*w)
            s.cut([(0, .46*w), (side*.71*w, -.18*w), (side*.7*w, .52*f), (0, f)],
                  SILVER, -2, .5, (side*.36*w, .47*f, .5+.29*w))
    s.jewel(0, neck+.46*w, 2, .36*w, .69*w, GEM, 4)
    _aim(s, start, tail, dx, dy, d)


def _aim(s, start, origin, dx, dy, d):
    """Take local +Y to the indicated direction."""
    _pose(s, start, degrees(atan2(-dx, dy)), *origin, d)


def _hilt(s, w, grip):
    # Cut crystal pommel, fluted handle and an upswept guard. The blade starts at zero.
    s.tube([(0, -grip, 0), (0, -.72*grip, 0), (0, -.25*grip, 0), (0, 0, 0)], STEEL,
           [.55*w, .42*w, .57*w, .52*w])
    for t in (.32, .61, .89):
        s.tube([(0, -t*grip-1.2, 0), (0, -t*grip+1.2, 0)], GOLD, .59*w)
    s.jewel(0, -grip, -.22*w, .84*w, .85*w, SILVER)
    _rib(s, [(x*w, y*w, 2, r*w) for x, y, r in
             [(-2.38, .77, .18), (-1.8, .04, .41), (0, -.19, .59), (1.8, .04, .41), (2.38, .77, .18)]], GOLD)
    s.jewel(0, 0, 4, .86*w, 1.02*w)


def _blade(s, base, tip, d, w, grip, metal=SILVER):
    start = len(s.bm.verts)
    dx, dy = tip[0]-base[0], tip[1]-base[1]
    length = hypot(dx, dy)
    _rib(s, [(0, 0, 0, .69*w), (0, .18*length, 0, w), (0, .72*length, 1, .74*w),
             (0, length, 1, .56)], metal)
    _hilt(s, w*.85, grip)
    _aim(s, start, base, dx, dy, d)


# Flights and looses ---------------------------------------------------------


def barrage(s):
    # A six-step salvo, the middle pair racing out in front.
    for i, lead in enumerate((0, 17, 26, 19, 9, -8)):
        x = 15*i-37.5
        _flight(s, (x-10, lead-43), (x+9, lead+24), 7-2*abs(2*i-5), 7.6,
                GEM if i in (2, 3) else SILVER)
        _rib(s, [(x-15, lead-60, 0, .4), (x-8, lead-33, 1, 3), (x-4, lead-19, 1, .6)], GOLD)


def triple_volley(s):
    for side in (-1, 1):
        _flight(s, (side*3, -34), (side*48, 27), -3, 12)
    _flight(s, (0, -44), (0, 54), 4, 14)
    s.jewel(0, -24, 7, 9, 11, GEM, 6)


def piercing_shot(s):
    # A single line through four receding hoops. Front and back halves really
    # pass in front of and behind the shaft rather than sitting on its face.
    for i in range(4):
        r, y = 27-3*i, -26+14*i
        s.tube([(x, y+a*.28, -a*.43) for x, a in ellipse(0, 0, r, r, 16)],
               SILVER if i%2 else GOLD, 2.6, 6, True)
    _flight(s, (0, -59), (0, 60), 0, 14)
    _pose(s, 0, -40)


def snap_shot(s):
    # The string and the short bow frame a weeping dose of venom.
    _rib(s, [(-44, -14, -4, 1), (-36, -7, -3, 4), (-31, 10, -3, 6), (-18, 22, -2, 6),
             (0, 25, -2, 4), (18, 22, -2, 6), (31, 10, -3, 6), (36, -7, -3, 4), (44, -14, -4, 1)], steps=3)
    s.tube([(-43, -13, -4), (0, -42, -4), (43, -13, -4)], GOLD, 1.55, 6)
    _flight(s, (0, -43), (0, 55), 2, 13, GEM)
    _pose(s, 0, -37)
    _drop(s, 35, -15, 4, 8.5)
    _drop(s, 18, -29, 2, 4.2)


def rain_of_ash(s):
    # Two ranks of falling fire; no fletching, just ragged cinder tails.
    for i, (x, y) in enumerate([(-41, -10), (-14, -3), (14, -3), (41, -10),
                                (-39, -38), (-13, -52), (13, -52), (39, -38)]):
        d = -5 if i < 4 else 4
        _flight(s, (x*.85-6, y+43), (x, y), d, 9, GOLD if i < 4 else SILVER, False)
        _rib(s, [(x-5, y+19, d+1, .6), (x-6, y+30, d+1, 5.6),
                 (x-11, y+42, d, 2.8), (x-8, y+56+(i%3)*4, d, .5)], GEM)


def skewer(s):
    # Six pierced lozenges stack tightly on the shank of a massive broadhead.
    _flight(s, (0, -54), (0, 57), 0, 21, SILVER, False)
    for i, r in enumerate((11, 16, 21, 24, 20, 14)):
        y = -41+i*9
        s.tube([(-r, y, 0), (-.44*r, y-2, 6), (0, y-3, 8), (.44*r, y-2, 6),
                (r, y, 0), (0, y+3, -8)], GOLD if i%2 else SILVER, 2.85, 6, True)
    s.jewel(0, 23, 6, 8, 14, GEM, 4)
    # Long side bevels exaggerate the weight of the point over the skewered stack.
    for side in (-1, 1):
        _rib(s, [(side*26, 1, -3, .5), (side*22, 21, -3, 5), (side*9, 42, -3, .5)], GOLD, steps=3)
    _pose(s, 0, 26)


def twin_nock(s):
    # Paired arrows straddle a small open sight.
    for side in (-1, 1):
        _flight(s, (side*15, -47), (side*25, 48), -3, 14)
        _spark(s, 0, side*19-3, 1, 3.2, 6, GOLD)
    s.ring(0, -3, 0, 12, 2.8, GOLD, 16)
    s.jewel(0, -3, 4, 7, 7)


def heron_flight(s):
    # Swept pinions give way to the bent neck, crest and gilded bill.
    for i in range(3):
        _flight(s, (-4+10*i, -23+5*i), (-51+8*i, 7+20*i), -5+3*i, 8.6, SILVER, False)
    _rib(s, [(-37, -41, -1, .7), (-14, -24, 1, 9), (4, -16, 2, 13), (19, -7, 3, 9),
             (21, 4, 4, 6), (12, 17, 4, 5), (14, 26, 4, 5), (24, 30, 4, 8), (33, 29, 4, 4)])
    _rib(s, [(30, 30, 4, 5), (55, 26, 4, .4)], GOLD)
    _rib(s, [(24, 33, 1, 4), (8, 37, 1, 3), (-5, 32, 1, .5)], GEM)
    s.jewel(24, 31, 9, 3.8, 3.8)
    s.jewel(-3, -14, 9, 8, 6)


def belfry_bolt(s):
    # A tolling bell; its clapper breaks through the flared lip as an ice bolt.
    s.ring(0, 39, -3, 9, 3.8, GOLD, 16)
    courses = [(-16, 39), (-11, 39), (-6, 31), (4, 27), (19, 25), (29, 19), (35, 7)]
    s.loft([[(x, y, z-3) for x, z in ellipse(0, 0, r, .39*r, 16)] for y, r in courses],
           STEEL, [GOLD, SILVER, GOLD, SILVER, SILVER, GOLD])
    for side in (-1, 1):
        _rib(s, [(side*37, 7, -2, 1), (side*40, 20, -1, 3), (side*30, 35, -1, .6)], GOLD)
        _spark(s, side*20, -1, 5, 4, 9)
    _flight(s, (0, 28), (0, -53), 13, 16, GEM)
    _pose(s, 0, 0, depth=.83)


def rime_fan(s):
    # Three barbed ice crystals sharing a branching snowflake at the root.
    for a in (54, -54, 0):
        first = len(s.bm.verts)
        height = 82 if a == 0 else 64
        _rib(s, [(0, 0, -2, 4), (0, height-31, -1, 6), (0, height-22, 0, 12),
                 (0, height, 1, .5)], GEM, SILVER)
        for side in (-1, 1):
            _rib(s, [(0, height-32, 1, 3.2), (side*12, height-21, 1, 4),
                     (side*15, height-11, 2, .5)])
        _pose(s, first, a, y=-31)
    for side in (-1, 1):
        _rib(s, [(0, -30, 1, 4), (side*24, -40, 2, 6), (side*36, -38, 2, .6)])
    s.ring(0, -27, 4, 14, 2.6, SILVER, 12)
    s.jewel(0, -27, 5, 13, 15, GEM, 6)


def briar_volley(s):
    for side in (-1, 1):
        x = 19*side
        _flight(s, (x, -48), (x, 49), 0, 15)
        for y in (-18, 1):
            _rib(s, [(x, y+9, 2, 3), (x+side*10, y+6, 2, 5), (x+side*20, y-8, 3, .7)], GEM)
    # A thorny strand binds the pair.
    _rib(s, [(-45, 7, 3, .6), (-32, -10, 5, 4), (-15, -17, 6, 5), (5, -11, 5, 5),
             (23, -4, -6, 4), (36, -10, -5, 3), (44, -23, -4, .5)], GOLD)
    _spark(s, 0, -9, 6, 6, 13)


# Edges and points ----------------------------------------------------------


def double_slash(s):
    # The two glints sit at opposite ends of the strokes.
    for side in (-1, 1):
        _rib(s, [(-48, -29+side*15, 0, .6), (-27, -8+side*15, 1, 7),
                 (-3, 9+side*15, 2, 11), (22, 21+side*15, 2, 8), (49, 28+side*15, 1, .6)], steps=4)
        x, y = -side*20, side*15+(-4 if side == 1 else 20)
        s.jewel(x, y, 7, 6, 14, GEM, 4)
        _rib(s, [(-31, -26+side*15, -2, .6), (-4, -6+side*15, -1, 2.7),
                 (20, 5+side*15, -1, .4)], GOLD, steps=3)


def lunge_thrust(s):
    # The guard breaks two forward-pointing chevrons into a rushing lane.
    for y in (-32, -11):
        for side in (-1, 1):
            _rib(s, [(side*32, y-16, -5, .5), (side*19, y+6, -4, 6), (0, y+19, -3, 3)],
                 GEM if y == -11 else GOLD, steps=2)
    _blade(s, (0, -17), (0, 61), 3, 10, 26)
    _pose(s, 0, -45)


def spin_slash(s):
    # Three scimitar-shaped vanes turning around one hub.
    for angle in (0, 120, 240):
        first = len(s.bm.verts)
        _rib(s, [(0, 0, 0, 5), (18, 3, 0, 8), (34, 16, 1, 10), (35, 30, 2, 9),
                 (24, 41, 2, 6), (6, 49, 3, 3), (-11, 50, 3, .5)])
        _rib(s, [(10, 9, 0, 1), (18, 20, 1, 4), (15, 31, 2, 3), (3, 39, 2, .5)], GOLD)
        _pose(s, first, angle)
    s.ring(0, 0, 5, 14, 2.8, GOLD, 18)
    s.jewel(0, 0, 5, 12, 12)


def backstab(s):
    # Back of a hooded mantle, two shoulder folds and a glint at the blind spot.
    s.loft([[(x, y, z) for x, z in ellipse(7, 0, w, h, 12)] for y, w, h in
            [(-9, 23, 7), (9, 26, 10), (29, 22, 9), (41, 14, 7), (46, 4, 2)]],
           STEEL, [GOLD, STEEL, STEEL, SILVER])
    for side in (-1, 1):
        _rib(s, [(7, -46, 0, 3), (7+side*17, -31, 0, 12), (7+side*34, -22, 0, 10),
                 (7+side*44, -28, 0, 1)], STEEL)
        _rib(s, [(7, -24, 2, 5), (7+side*20, -9, 3, 7), (7+side*27, 9, 3, .6)])
    _blade(s, (-24, 17), (7, -19), 11, 9, 23)
    _spark(s, 7, -20, 13, 7, 14)


def quick_cut(s):
    # A single short blade cutting a bright quarter-moon wake.
    _arc(s, -47, 36, 89, 73, -89, -3, -2, 8.5)
    _arc(s, -47, 36, 72, 56, -78, -18, -3, 2.8, GOLD, 9)
    _blade(s, (-20, 18), (39, 28), 4, 10, 22)
    _spark(s, 39, 27, 6, 7, 15)
    _pose(s, 0, 17)


def heavy_swing(s):
    _rib(s, [(-46, -30, -4, .6), (-45, 0, -4, 6), (-32, 25, -4, 9),
             (-10, 42, -4, 7), (18, 48, -4, 1)], GOLD, steps=3)
    _rib(s, [(-31, -14, -3, .5), (-23, 9, -3, 4), (-4, 25, -3, .6)], GEM, steps=3)
    # A very broad, squared-off falling edge.
    _rib(s, [(0, 12, 1, 11), (0, -3, 1, 15), (0, -40, 2, 17), (0, -57, 2, 1)])
    _spark(s, 0, -18, 9, 5, 17)
    start = len(s.bm.verts)
    _hilt(s, 12, 31)
    _pose(s, start, 180, y=12, z=1)
    _pose(s, 0, 26)


def quick_stab(s):
    # Short, broad point. The four rays are the contact, not another blade.
    _blade(s, (-19, -11), (31, 16), 2, 13, 26)
    for a in (-102, -31, 54, 119):
        u, v = cos(radians(a)), sin(radians(a))
        _rib(s, [(31+8*u, 16+8*v, 0, 2), (31+15*u, 16+15*v, 1, 4),
                 (31+30*u, 16+30*v, 0, .6)], GOLD)
    s.ring(31, 16, -2, 10, 2.3, GOLD, 14)
    _spark(s, 31, 16, 4, 6, 11)


def butchers_cut(s):
    # Curled wake, butcher's cleaver with a dark hanging eye, and a single drip.
    _arc(s, -8, 2, 39, 40, 122, 326, -4, 5.5, GOLD)
    start = len(s.bm.verts)
    _hilt(s, 7.5, 27)
    shape = [(-9, 0), (-12, 60), (-4, 66), (28, 69), (21, 54), (19, 11), (4, 0)]
    s.plate(shape, STEEL, -5, 3, 2, GOLD)
    _rib(s, [(5, 2, 3, .8), (14, 15, 3, 9), (15, 49, 3, 10), (26, 68, 3, .6)], SILVER, SILVER)
    s.ring(-2, 54, 4, 5, 2.2, GOLD, 12)
    _pose(s, start, -51, -16, -12, 2)
    _drop(s, 29, -27, 6, 7)


def gut_hook(s):
    _rib(s, [(-23, 10, 0, 7), (-28, -10, 1, 10), (-24, -30, 2, 11),
             (-6, -40, 2, 10), (12, -36, 3, 10), (26, -20, 3, 12), (31, 4, 4, 9), (29, 45, 4, .6)], steps=3)
    _rib(s, [(27, 13, 2, 5), (18, 2, 3, 6), (7, -6, 4, .5)], GOLD)
    start = len(s.bm.verts)
    _hilt(s, 8, 26)
    _pose(s, start, 164, -23, 10)
    _drop(s, 1, 3, 2, 7)


def knife_work(s):
    # Three short close-set stabs, one below the next.
    for i in range(3):
        y = 29-i*29
        _blade(s, (-25+i*8, y-5), (34+i*8, y+8), i*3-3, 7.6, 18)
    _pose(s, 0, 14)


def wide_sweep(s):
    _arc(s, 0, 9, 47, 45, 22, -202, -2, 11, n=24)
    _arc(s, 0, 9, 34, 30, 8, -185, -2, 3, GOLD)
    _blade(s, (-12, 11), (49, 24), 4, 9, 22)
    _spark(s, -45, 18, 3, 5, 11)
    _spark(s, 45, 22, 5, 6, 13)


def executioner(s):
    # A narrow drop between two gold rails. Skull set into the angled falling die.
    for side in (-1, 1):
        x = side*33
        _rib(s, [(x, -48, -3, 1), (x, -32, -3, 5), (x, 31, -3, 5), (x, 49, -3, .6)], GOLD)
    s.plate([(-29, 29), (0, 42), (29, 29), (29, -1), (-29, -33)], STEEL, -6, 2, 2, GOLD)
    _rib(s, [(-29, -28, 2, 5), (-9, -18, 2, 7), (26, 0, 2, 6)])
    s.plate([(-9, -5), (-10, 2), (-17, 5), (-18, 16), (-12, 25), (0, 29),
             (12, 25), (18, 16), (17, 5), (10, 2), (9, -5)], SILVER, 2, 9, 2, SILVER)
    for side in (-1, 1):
        s.cut([(side*3, 11), (side*14, 16), (side*12, 6), (side*6, 6)], STEEL,
              8, 10, (side*9, 10, 11), STEEL)
    _spark(s, 0, 3, 10, 3, 5, STEEL)
    _drop(s, -12, -40, 1, 6.5)


def three_strike(s):
    for side in (-1, 1):
        z = -4 + 3*side
        _rib(s, [(side*47, 42, z, .6), (side*26, 32, z, 6), (side*4, 12, z, 8),
                 (-side*12, -12, z, 6), (-side*19, -33, z, .6)], steps=4)
    # The wider third wave rolls over the first two.
    _rib(s, [(-50, 1, 2, 1), (-31, -19, 3, 9), (0, -32, 4, 14), (31, -19, 3, 9), (50, 1, 2, 1)], steps=3)
    for x in (-14, 0, 14):
        _spark(s, x, -29 if x else -33, 11, 5 if x else 7, 9 if x else 16)


def crosscut(s):
    for side in (-1, 1):
        _rib(s, [(side*44, 45, 4*side, .5), (side*18, 24, 4*side, 9),
                 (0, 0, 4*side, 11), (-side*19, -23, 4*side, 9), (-side*44, -45, 4*side, .5)], steps=3)
        _rib(s, [(side*42, 23, 0, .5), (side*26, 9, 0, 3), (side*14, -10, 0, .6)], GOLD)
    s.ring(0, 0, 10, 13, 2.6, GOLD, 16)
    s.jewel(0, 0, 10, 11, 13, GEM, 4)


def needle_rush(s):
    # A needle with an open eye, trailing two looped streamers as it darts.
    s.tube([(x, y, 0) for x, y in ellipse(0, -29, 8, 16, 16)], SILVER, 3.4, 7, True)
    _rib(s, [(0, -18, 0, 6), (0, -8, 1, 8), (0, 55, 2, .5)])
    for side in (-1, 1):
        _rib(s, [(0, -30, side*5, 3), (side*19, -14, 2, 6), (side*23, 1, 2, 4),
                 (side*14, 32, 1, .5)], GEM, steps=3)
        _rib(s, [(side*36, -27, -3, .4), (side*32, 0, -2, 3), (side*20, 20, -2, .6)], GOLD)
    s.jewel(0, -12, 5, 6, 9)
    _pose(s, 0, -34)


def silk_reprise(s):
    # A folded silk sash; the thin upper stroke returns as a heavy iced hem.
    _rib(s, [(-45, 28, -1, .6), (-17, 39, -1, 4), (17, 34, 0, 6), (35, 22, 0, 6),
             (39, 9, 0, 5), (31, 0, 0, 6), (0, -5, -1, 7), (-29, -12, 0, 8),
             (-35, -26, 1, 10), (-20, -38, 2, 11), (13, -35, 3, 12), (47, -15, 3, .7)], steps=4)
    _rib(s, [(-48, 14, 0, .5), (-18, 21, 0, 3), (11, 14, 0, 4), (27, 2, 1, .5)], GEM, steps=3)
    _rib(s, [(-18, -11, 3, .6), (4, -17, 3, 4), (23, -12, 3, .5)], GOLD, steps=3)
    _spark(s, -21, -38, 9, 7, 12)
    _spark(s, 31, 24, 4, 5, 10)
    _pose(s, 0, 20)


def meridian_fall(s):
    # Armillary meridians split by a single plunging silver line.
    for r in (18, 38):
        s.tube([(x, y, -5) for x, y in ellipse(0, 3, r, 35, 24)], GOLD, 2.8, 6, True)
    _arc(s, 0, 1, 50, 17, 5, -185, 0, 5, GEM)
    _blade(s, (0, 23), (0, -54), 5, 11, 22)
    for side in (-1, 1):
        _spark(s, side*38, 2, 1, 6, 12)


def amber_hew(s):
    # One bearded axe, with a large honey-coloured inclusion under the bit.
    s.tube([(-33, -43, 0), (-19, -18, 0), (8, 19, 0), (22, 40, 0)], GOLD, [7, 5, 6, 8])
    for x, y in ((-33, -43), (-28, -34), (-23, -25)):
        s.tube([(x, y, 0), (x+2, y+3, 0)], STEEL, 7.7)
    s.plate([(-18, 31), (-8, 46), (15, 34), (44, 30), (39, 4), (26, -16),
             (5, -24), (12, -6), (1, 10)], GOLD, -7, 4, 2, STEEL)
    _rib(s, [(41, 37, 4, .5), (43, 12, 5, 9), (35, -7, 5, 10), (17, -21, 5, 8),
             (-2, -27, 4, .6)], SILVER, GOLD, steps=4)
    s.jewel(15, 14, 5, 14, 17, GEM, 7)
    _rib(s, [(-44, 10, -4, .5), (-32, 28, -4, 4), (-16, 39, -4, 1)], GEM)


def searing_arc(s):
    # Flickering tongues follow the cut; the leading arc stays unbroken.
    for i, x in enumerate((-31, -11, 10, 30)):
        y = -24+.014*x*x
        top = (26, 47, 30, 41)[i]
        _rib(s, [(x, y, -3, 5), (x-5, y+.32*(top-y), -2, 9), (x+1, y+.68*(top-y), 0, 6),
                 (x-3, top, 1, .5)], GEM, GOLD, steps=2)
    _rib(s, [(-54, 12, 3, .7), (-34, -15, 3, 7), (-6, -29, 4, 11),
             (21, -26, 4, 11), (40, -12, 4, 7), (51, 15, 3, .5)], steps=3)
    _arc(s, -1, 2, 48, 49, 205, 330, -3, 3.3, GOLD, 12)
    _spark(s, -4, -20, 10, 7, 19)


# Impacts -------------------------------------------------------------------


def ground_breaker(s):
    # A ring torn into raised stone wedges by the downward blow.
    for i in range(8):
        start = len(s.bm.verts)
        reach = 42+7*(i%3)
        s.cut([(-5, 14), (-13, reach-8), (3, reach), (14, reach-13), (7, 17)],
              SILVER if i%2 else STEEL, -9, -4, (2, 28, 5))
        _pose(s, start, i*45, depth=.9)
    _blade(s, (0, 23), (0, -12), 7, 12, 22)
    for side in (-1, 1):
        _rib(s, [(0, -10, 8, 3), (side*17, -17, 7, 5), (side*37, -13, 5, 1)], GOLD, steps=3)
    _spark(s, 0, -15, 11, 9, 16)


def fault_stamp(s):
    # Armoured boot landing on two halves of a zig-zag fault.
    s.plate([(-23, 42), (6, 42), (7, 12), (18, 2), (39, -3), (42, -16),
             (-26, -16), (-25, 4)], STEEL, -6, 4, 2.5, GOLD)
    _rib(s, [(-9, 42, 4, 17), (-9, 29, 4, 15), (-9, 8, 4, 11), (-9, -2, 4, 1)])
    _rib(s, [(3, 9, 5, 2), (13, -1, 5, 8), (29, -7, 5, 8), (41, -12, 5, 2)])
    s.ring(-10, 6, 9, 9.5, 2, GOLD, 12)
    s.jewel(-10, 6, 9, 9, 9)
    s.cut([(-47, -20), (1, -20), (-14, -32), (-8, -35), (-24, -46), (-42, -38)],
          SILVER, -5, 1, (-27, -30, 8))
    s.cut([(13, -20), (49, -20), (38, -39), (-11, -48), (5, -34), (-2, -31)],
          SILVER, -5, 1, (22, -32, 9))
    _rib(s, [(7, -19, 4, 2), (-8, -31, 4, 4), (-1, -35, 4, 2), (-18, -48, 4, .5)], GEM)
    for side in (-1, 1):
        _spark(s, side*40, 10, -3, 4, 11, GOLD)


def cairn_choir(s):
    # Three irregular, balancing stones singing out two distinct ripples.
    for x, y, w, h, lean in ((0, -17, 31, 12, 4), (-4, 5, 23, 11, -9), (2, 25, 15, 10, 8)):
        start = len(s.bm.verts)
        s.loft([[(a, b, d) for a, b in ellipse(0, 0, w*k, h*k, 7, .2)]
                for d, k in ((-8, .75), (-3, 1), (4, .91), (10, .54))], SILVER, [STEEL, GOLD, SILVER])
        _pose(s, start, lean, x, y)
    for side in (-1, 1):
        _arc(s, 0, 3, 37, 38, (135 if side < 0 else -45), (225 if side < 0 else 45), -3, 3, GOLD, 9)
        _arc(s, 0, 3, 49, 51, (140 if side < 0 else -40), (220 if side < 0 else 40), -3, 4, SILVER, 9)
    s.jewel(2, 26, 10, 8, 7, GEM, 6)
    _spark(s, 0, 46, 2, 4, 8)


def glacier_crash(s):
    # The far half of the pressure wave disappears behind a crown of split ice.
    s.tube([(x, y, -6) for x, y in ellipse(0, -11, 48, 23, 26)], GOLD, 3.2, 6, True)
    for x, y, reach, w in [(-39, 20, -22, 9), (34, 30, 18, 10), (0, 52, -4, 14),
                           (-23, 4, -9, 9), (20, 10, 6, 9)]:
        z = 3 if y < 15 else -3
        _rib(s, [(reach, -24, z, .55*w), ((reach+x)*.5, (y-24)*.5, z, w), (x, y, z+2, .6)],
             GEM, SILVER)
    _arc(s, 0, -11, 49, 24, 174, 366, 8, 7)
    for side in (-1, 1):
        _spark(s, side*29, -31, 12, 4, 10)
    _spark(s, 0, -34, 12, 9, 17)


# Living motifs -------------------------------------------------------------


def moth_stitch(s):
    # A split abdomen forms the two stitch points. Eyespots set into folded wings.
    for side in (-1, 1):
        def wing(points, d, x, y):
            s.cut([(side*u, v) for u, v in points], SILVER, d-7, d, (side*x, y, d+10))
        wing([(4, 8), (29, 0), (37, -13), (28, -30), (17, -36), (9, -16)], -4, 21, -13)
        wing([(3, 6), (22, 25), (49, 34), (45, 8), (36, -3), (16, -7)], 1, 28, 11)
        s.ring(side*30, 12, 9, 8, 2, GOLD, 12)
        s.jewel(side*30, 12, 9, 8, 8)
        _spark(s, side*21, -15, 6, 4, 8)
        _rib(s, [(side*3, 13, 2, 2), (side*7, 28, 1, 3), (side*19, 40, 1, .5)], GOLD)
        _rib(s, [(side*4, 7, 5, 4), (side*6, -9, 6, 5), (side*4, -48, 6, .5)])
    s.jewel(0, 10, 8, 8, 12, GEM, 6)


def reedwake(s):
    # A reed spear trails a pair of split leaves and a widening wake.
    s.tube([(0, -54, 0), (0, 25, 0)], GOLD, 3.9)
    _rib(s, [(0, 3, 1, 4), (0, 20, 1, 12), (0, 34, 2, 10), (0, 57, 2, .6)])
    s.jewel(0, 18, 8, 5, 10, GEM, 4)
    for side in (-1, 1):
        _rib(s, [(0, -33, 0, 2), (side*13, -16, 1, 7), (side*21, 2, 2, 6),
                 (side*23, 30, 2, .5)], GEM, steps=3)
        _rib(s, [(side*5, -5, -4, 1), (side*16, -26, -3, 5), (side*38, -42, -2, .5)], steps=3)
        _rib(s, [(side*25, -7, -4, .5), (side*30, -19, -3, 3), (side*46, -30, -3, .6)], GOLD, steps=3)
    _pose(s, 0, -31)


def viper_fangs(s):
    # Slit pupils and unequal fangs set high and low in the open jaw.
    s.cut([(-43, 34), (-22, 42), (0, 36), (22, 42), (43, 34), (34, 4), (0, -7), (-34, 4)],
          STEEL, -7, 0, (0, 18, 9))
    for side, length in ((-1, 31), (1, 50)):
        _rib(s, [(side*44, 36, 1, 2), (side*29, 31, 4, 8), (side*10, 19, 5, 6), (0, 5, 6, 2)])
        _rib(s, [(side*26, 5, 1, 10), (side*26, -9, 2, 10),
                 (side*21, -length*.72, 3, 6), (side*10, -length, 3, .5)], steps=4)
        s.jewel(side*23, 16, 6, 10, 8)
        _spark(s, side*23, 16, 12, 2.3, 6, STEEL)
    _drop(s, -10, -44, 5, 4.7)
    _spark(s, 0, 29, 9, 6, 12, GOLD)


RECIPES = {
    'barrage': barrage, 'triple_volley': triple_volley, 'piercing_shot': piercing_shot,
    'double_slash': double_slash, 'lunge_thrust': lunge_thrust, 'spin_slash': spin_slash,
    'backstab': backstab, 'snap_shot': snap_shot, 'quick_cut': quick_cut,
    'heavy_swing': heavy_swing, 'quick_stab': quick_stab, 'butchers_cut': butchers_cut,
    'gut_hook': gut_hook, 'knife_work': knife_work, 'ground_breaker': ground_breaker,
    'wide_sweep': wide_sweep, 'executioner': executioner, 'rain_of_ash': rain_of_ash,
    'skewer': skewer, 'three_strike': three_strike, 'twin_nock': twin_nock,
    'crosscut': crosscut, 'fault_stamp': fault_stamp, 'needle_rush': needle_rush,
    'heron_flight': heron_flight, 'belfry_bolt': belfry_bolt, 'silk_reprise': silk_reprise,
    'meridian_fall': meridian_fall, 'amber_hew': amber_hew, 'cairn_choir': cairn_choir,
    'moth_stitch': moth_stitch, 'reedwake': reedwake, 'rime_fan': rime_fan,
    'briar_volley': briar_volley, 'searing_arc': searing_arc,
    'glacier_crash': glacier_crash, 'viper_fangs': viper_fangs,
}

TINTS = {
    'barrage': 'ff9632', 'triple_volley': 'e45c38', 'piercing_shot': '50dfff',
    'double_slash': 'ff5141', 'lunge_thrust': '60ceff', 'spin_slash': '68f5dc',
    'backstab': 'c65aff', 'snap_shot': '9bea37', 'quick_cut': 'ffcc45',
    'heavy_swing': 'ff7029', 'quick_stab': 'f65875', 'butchers_cut': 'ec293a',
    'gut_hook': 'ee3845', 'knife_work': 'ff5c30', 'ground_breaker': 'ffa537',
    'wide_sweep': '79efff', 'executioner': 'ff2637', 'rain_of_ash': 'ff5321',
    'skewer': 'ff6532', 'three_strike': 'ff9345', 'twin_nock': '4cddf5',
    'crosscut': 'ff324f', 'fault_stamp': 'ffad29', 'needle_rush': 'ff5094',
    'heron_flight': '54eabd', 'belfry_bolt': '61d4ff', 'silk_reprise': '83ddff',
    'meridian_fall': '67caff', 'amber_hew': 'ff940c', 'cairn_choir': 'ffb63b',
    'moth_stitch': 'b4f757', 'reedwake': '67e693', 'rime_fan': '85eaff',
    'briar_volley': '87ea39', 'searing_arc': 'ff4e13', 'glacier_crash': '52bdff',
    'viper_fangs': 'a8ef26',
}
