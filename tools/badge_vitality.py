"""Small reliefs for the body, bounty and elemental perks. Coordinates are
right/up/out in the portal forge. The stone is tinted per casting, not per tier.
"""
from math import cos, pi, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_rewards import blade, heart_outline


def _place(points, x=0, y=0, scale=1, angle=0):
    c, t = scale*cos(angle), scale*sin(angle)
    return [(x+c*u-t*v, y+t*u+c*v) for u, v in points]


def _mirror(half):
    return half + [(-x, y) for x, y in half[-2:0:-1]]


def _boss(s, edge, x, y, z, metal=SILVER, h=10, rim=GOLD):
    # z is the table, (x, y) the centre of contraction. The bright lip
    # turns back into a fine dark channel before the swelling central face.
    levels = [(.91, -1), (1, -.72), (1, -.46), (.89, -.27), (.82, -.31), (.65, -.07), (.38, 0)]
    rings = [[(x+(u-x)*k, y+(v-y)*k, z+d*h) for u, v in edge] for k, d in levels]
    s.loft(rings, metal, [STEEL, STEEL, rim, STEEL, metal, metal])


def _box(x, y, w, h, k):
    return [(x+u, y+v) for u, v in [(-w+k, h), (w-k, h), (w, h-k), (w, -h+k),
                                    (w-k, -h), (-w+k, -h), (-w, -h+k), (-w, h-k)]]


def _ray(s, a, b, width, z, metal=SILVER):
    # Offset the high point towards the root; the long planes catch a glint
    # even when the tip has shrunk to a single pixel.
    u, v = b[0]-a[0], b[1]-a[1]
    k = width / (u*u+v*v)**.5
    x, y = a[0]+.31*u, a[1]+.31*v
    s.cut([a, (x-k*v, y+k*u), b, (x+k*v, y-k*u)], metal,
          z-4, z, (x, y, z+width*.8))


def _glint(s, x, y, z, r):
    edge = _mirror([(0, 1.3), (.22, .24), (1, 0), (.22, -.24), (0, -1.3)])
    s.cut(_place(edge, x, y, r), SILVER, z-3, z, (x, y, z+5))
    s.jewel(x, y, z+2, r*.31, r*.38, GEM, 4)


def _cross(s, x, y, z, r):
    edge = [(1, 3), (1, 1), (3, 1), (3, -1), (1, -1), (1, -3),
            (-1, -3), (-1, -1), (-3, -1), (-3, 1), (-1, 1), (-1, 3)]
    s.plate(_place(edge, x, y, r/3), STEEL, z-9, z-3, 1.4, GOLD)
    s.plate(_place(edge, x, y, r*.27), GEM, z-4, z+1, 1.3, SILVER)
    s.jewel(x, y, z, .3*r, .3*r, GEM, 4)


def _bolt(s, x, y, z, k):
    edge = [(0, 46), (28, 46), (7, 9), (30, 12), (-18, -51), (-8, -11), (-31, -14)]
    s.plate(_place(edge, x, y, k), GOLD, z-8, z, 1.9, STEEL)
    for part, u, v in [([(2, 42), (21, 42), (0, 5), (-24, -9)], 0, 17),
                        ([(-24, -9), (0, 5), (21, 8), (-12, -36), (-3, -6)], 3, -2)]:
        s.cut(_place(part, x, y, k), GEM, z-2, z+.4, (x+u*k, y+v*k, z+6))
    s.jewel(x, y, z+4, 5*k, 7*k, SILVER, 4)


def _skull(s, x, y, z, k):
    # A short-jawed death's head. The pronounced brow overhangs two black
    # recessed settings; the teeth are separate castings with daylight between.
    outline = _mirror([(0, 39), (14, 37), (26, 29), (34, 17), (35, 5), (31, -6),
                       (34, -14), (28, -21), (20, -23), (17, -29), (0, -30)])
    _boss(s, _place(outline, x, y, k), x, y, z, h=15)
    for sign in (-1, 1):
        socket = [(4, 1), (22, 10), (28, 5), (26, -8), (19, -14), (9, -12)]
        _boss(s, [(x+sign*u*k, y+v*k) for u, v in socket], x+16*k*sign, y-2*k, z+2,
              STEEL, 6, SILVER)
        s.jewel(x+15*k*sign, y-4*k, z+1, 4*k, 5*k, GEM, 4)
        _ray(s, (x+sign*3*k, y+3*k), (x+sign*31*k, y+16*k), 4*k, z+1)
        for u, v in [(5, -32), (15, -30)]:
            a, b = x+u*sign*k, y+v*k
            _boss(s, _box(a, b, 4.5*k, 8*k, 2*k), a, b, z-1, h=7)
    s.cut(_place([(0, -9), (6, -23), (-6, -23)], x, y, k), STEEL,
          z-4, z+.15, (x, y-19*k, z+1))


def stamina_on_kill(s):
    _skull(s, -15, -9, 4, .95)
    _bolt(s, 19, 4, 9, 1)
    for a, b in [((-24, 28), (-32, 45)), ((-11, 30), (-7, 52)), ((29, -15), (47, -23))]:
        _ray(s, a, b, 4, 1, GOLD)


def deep_reserves(s):
    # A stored charge in a double-walled reservoir, with a raised plus seal.
    s.ring(0, 0, -4, 39, 6, SILVER)
    s.ring(0, 0, -1, 33, 2.5, GOLD)
    _bolt(s, -3, 2, 6, 1.03)
    _cross(s, 29, -26, 12, 19)
    for x, y in [(-34, 19), (-38, -8), (37, 12)]:
        s.jewel(x, y, 1, 4, 5)


def victors_breath(s):
    # Two swept wings carry the last breath upward from a vanquished skull.
    for sign in (-1, 1):
        for i in range(3):
            blade(s, [(sign*x, y-14*i, -4+i, w, h) for x, y, w, h in
                      [(9, -3, 3, 2), (24, 4, 8, 5), (41, 17, 7, 5), (51-4*i, 36, .6, 1)]],
                  GOLD if i == 1 else SILVER)
    _skull(s, 0, -16, 7, .8)
    _bolt(s, 0, 25, 11, .57)


def efficient_attacks(s):
    # Three clean, low-drag cuts. Leave the top left open for the saved charge.
    for i in range(3):
        x, y = 12*i, -13*i
        blade(s, [(-48+x, -19+y, -5, .5, 1), (-26+x, -11+y, 0, 5, 5),
                  (x, 9+y, 1, 9, 8), (15+x, 30+y, 1, 6, 5),
                  (24+x, 49+y, 0, .5, .8)], SILVER)
    _bolt(s, -23, 20, 6, .63)
    s.jewel(0, 9, 7, 4.7, 6.2, GEM, 6)
    s.jewel(12, -4, 7, 4.7, 6.2, GEM, 6)
    _ray(s, (20, -24), (36, -31), 4, 1, GEM)
    _ray(s, (15, -31), (22, -44), 3.3, 1, GOLD)


def efficient_abilities(s):
    # The spell rose bends its two outside streams back into the charge.
    for i in range(8):
        a = i*pi/4
        r = 37 if i % 2 else 52
        _ray(s, (6*cos(a), 6*sin(a)), (r*cos(a), r*sin(a)),
             6 if i % 2 else 11, -4, GOLD if i % 2 else SILVER)
    for sign in (-1, 1):
        blade(s, [(sign*x, sign*y, 1, w, h) for x, y, w, h in
                  [(6, 39, .6, 1), (29, 30, 4, 3), (40, 12, 5, 4),
                   (40, -8, 4, 4), (33, -21, 1, 1)]], GOLD)
    _boss(s, ellipse(0, 0, 23, 26, 12), 0, 0, 5, STEEL)
    _bolt(s, 0, 0, 9, .68)


def efficient_skill(s):
    # A charge cradled by the two rising wings of the skill sigil.
    for sign in (-1, 1):
        for index in range(2):
            blade(s, [(sign*x, y-19*index, -4+index, w, h) for x, y, w, h in
                      [(9, -22, 1, 2), (28, -13, 7, 5), (42, 3, 6, 4), (51-index*6, 29, .5, 1)]],
                  GOLD if index else SILVER)
    _bolt(s, 0, 3, 7, .92)
    _glint(s, -24, 33, 3, 9)


def heal_on_kill(s):
    _skull(s, 0, -10, 5, 1.08)
    _cross(s, 0, 28, 11, 23)
    for t in (-1, 1):
        blade(s, [(t*x, y, -3, w, h) for x, y, w, h in
                  [(27, -29, 2, 2), (42, -14, 5, 4), (46, 4, 4, 4), (42, 22, .5, 1)]], SILVER)


def heal_on_hit(s):
    # An arrow through a healing cross; the shaft vanishes through its centre.
    _cross(s, -6, -6, 5, 40)
    s.tube([(-48, -48, 9), (-7, -7, 11)], GOLD, 3.8)
    for side in (-1, 1):
        fletch = [(-46, -46), (-46, -32), (-28, -14), (-30, -30)]
        if side < 0:
            fletch = [(v, u) for u, v in fletch]
        s.cut(fletch, SILVER, 4, 8, (-37-3*side, -37+3*side, 14))
    _ray(s, (-4, -4), (48, 48), 13, 6)
    for a in (-.1, .33, 1.24, 1.67):
        _ray(s, (29*cos(a), 29*sin(a)), (51*cos(a), 51*sin(a)), 4, 2, GOLD)


def vitality(s):
    edge = [(x, y+7) for x, y in heart_outline()]
    _boss(s, edge, 0, 0, 5, h=18)
    _boss(s, _place(edge, 0, 0, .77), 0, 0, 10, GEM, 9)
    pulse = [(-46, 4, 5), (-29, 4, 10), (-16, 4, 12), (-9, 14, 12),
             (0, -16, 12), (11, 23, 12), (19, 4, 12), (30, 4, 10), (46, 4, 5)]
    s.tube(pulse, STEEL, 4.5)
    s.tube([(x, y, z+3) for x, y, z in pulse], GOLD, 2.9)
    for side in (-1, 1):
        s.jewel(43*side, 4, 4, 6, 7, SILVER, 6)


def _drop(s, x, y, z, k):
    edge = _mirror([(0, 49), (10, 28), (26, 6), (33, -10), (32, -23),
                    (26, -34), (15, -42), (0, -45)])
    _boss(s, _place(edge, x, y, k), x, y-13*k, z, GEM, 14*k, SILVER)
    blade(s, [(x+u*k, y+v*k, z+d*k, w*k, h*k) for u, v, d, w, h in
              [(-6, 18, -1, .6, 1), (-16, 0, 0, 3, 2), (-18, -16, 0, 4, 3),
               (-12, -28, -1, 2, 2), (-5, -32, -1, .5, .8)]], SILVER)


def thick_blood(s):
    _drop(s, 0, 0, 8, 1.08)
    _drop(s, -34, 26, 3, .32)
    _drop(s, 40, 12, 4, .26)
    for sign in (-1, 1):
        s.tube([(sign*x, y, -1) for x, y in [(32, 1), (40, -14), (38, -29), (26, -44)]],
               GOLD, [1, 4, 3, .6])


def fortified_plate(s):
    # Scooped neck, two pauldrons, overlapping faulds and heart-shaped gorget.
    breast = _mirror([(0, 21), (13, 26), (21, 42), (36, 38), (31, 15),
                      (36, 0), (26, -22), (0, -35)])
    _boss(s, breast, 0, 0, 7, h=17)
    for sign in (-1, 1):
        arm = [(22, 39), (38, 43), (47, 34), (52, 13), (38, 17), (28, 11)]
        _boss(s, [(sign*x, y) for x, y in arm], 37*sign, 27, 9)
        s.jewel(sign*40, 28, 8, 4, 5)
    for i in range(3):
        y = -30+i*9
        edge = _mirror([(0, y+2), (28, y+12), (31, y), (0, y-15)])
        s.plate(edge, SILVER, -8+i*3, -1+i*3, 2, GOLD)
    _cross(s, 0, 0, 12, 19)


def field_dressing(s):
    # Rolled gauze with a visible hollow and a loose, folded tail.
    end = ellipse(-20, 13, 26, 30, 20)
    rings = [[(x+dx, y+dy, z) for x, y in end] for dx, dy, z in
             [(27, 3, -11), (21, 3, -7), (3, 1, 5), (0, 0, 7)]]
    s.loft(rings, SILVER, [GOLD, SILVER, GOLD])
    _boss(s, ellipse(-20, 13, 13, 16, 16), -20, 13, 9, STEEL, 5)
    s.tube([(-20+(14+i*.49)*cos(i*.4), 13+(16+i*.49)*sin(i*.4), 8) for i in range(22)],
           GOLD, 1.7, 6)
    strip = [(-38, -9), (-18, -13), (9, 5), (26, 9), (48, 2),
             (44, -41), (20, -36), (0, -45), (-23, -41)]
    s.plate(strip, SILVER, -5, 9, 2.4, GOLD)
    _cross(s, 20, -15, 14, 18)
    for x in (-19, -11, -3):
        s.tube([(x, -22, 9), (x+4, -31, 9)], STEEL, 1.5, 6)


def blood_high(s):
    # A sword rising above a full heart and two upward ranks.
    _ray(s, (0, -31), (0, 54), 15, 0)
    _ray(s, (0, 4), (0, 42), 4, 10, GEM)
    for sign in (-1, 1):
        for y in (-9, 11):
            chevron = [(sign*u, y+v) for u, v in [(16, 0), (32, 23), (50, 0),
                                                  (49, -12), (32, 7), (17, -13)]]
            s.plate(chevron, SILVER, -8, 0, 1.8, GOLD)
    _boss(s, _place(heart_outline(), 0, -19, .67), 0, -19, 10, GEM, 13, SILVER)
    s.jewel(0, -22, 9, 7, 11, GOLD, 4)


def regenerator(s):
    _cross(s, 0, 0, 7, 23)
    for sign in (-1, 1):
        # Two chasing ribbons with a widening, folded head.
        path = []
        for i in range(10):
            a = .12+i*.25
            path.append((sign*38*cos(a), sign*38*sin(a), -2, 1+i*.92, 2+i*.55))
        blade(s, path, SILVER)
        head = [(-12, 20), (-45, 33), (-37, -3)]
        s.cut([(sign*x, sign*y) for x, y in head], GOLD, -6, 2, (-33*sign, 20*sign, 11))
        s.jewel(-33*sign, 20*sign, 8, 5, 6)


def hard_target(s):
    shield = _mirror([(0, 46), (18, 37), (39, 34), (37, 3), (29, -19), (15, -37), (0, -48)])
    _boss(s, shield, 0, 3, 6, h=18)
    s.ring(0, 4, 6, 23, 4.5, STEEL, 24)
    s.ring(0, 4, 9, 22, 2.7, GOLD, 24)
    s.jewel(0, 4, 6, 16, 16)
    for sign in (-1, 1):
        s.jewel(sign*29, 25, 2, 4, 4, GOLD, 6)
        # Split, deflected fragments at the shield edges.
        _ray(s, (sign*31, -13), (sign*52, 8), 5, 2)
        _ray(s, (sign*36, -16), (sign*53, -20), 3, 0, GOLD)
    _ray(s, (0, -14), (0, -42), 5, 7, GOLD)


def speed_demon(s):
    mask = _mirror([(0, 29), (15, 21), (29, 19), (24, -4), (30, -12),
                    (15, -17), (10, -32), (0, -40)])
    _boss(s, mask, 0, 0, 7, STEEL, 15)
    for t in (-1, 1):
        blade(s, [(t*x, y, z, w, h) for x, y, z, w, h in
                  [(16, 12, 1, 9, 6), (28, 21, 1, 10, 8), (35, 34, 0, 6, 5),
                   (34, 49, -1, .5, 1)]], GOLD)
        for i in range(3):
            _ray(s, (14*t, 6-11*i), (t*(54-4*i), 16-17*i), 6-i*.6, -3)
        _ray(s, (2*t, -5), (t*27, 6), 5, 8, GEM)
        _ray(s, (t*8, -6), (t*5, -39), 5, 7)
        _ray(s, (2*t, 6), (t*30, 16), 6, 8)
        s.tube([(t*24, 12, 6), (t*34, 23, 7), (t*39, 36, 4)], SILVER, [1.5, 2.5, .5], 6)
        s.jewel(t*18, -12, 5, 4, 6, GOLD, 4)
    s.jewel(0, 16, 6, 7, 12, GEM, 6)


def _sight(s):
    for i in range(4):
        a = i*pi/2
        path = [(34*cos(a+t*.18), 34*sin(a+t*.18), -3) for t in range(-3, 4)]
        s.tube(path, SILVER, [4, 6, 7, 7, 7, 6, 4], 8)
        _ray(s, (51*cos(a), 51*sin(a)), (13*cos(a), 13*sin(a)), 7, 4, GOLD)


def crit_sharpshooter(s):
    _sight(s)
    s.jewel(0, 0, -4, 15, 15, GEM, 8)
    # The dart comes out of the picture plane, leaving the bullseye visible.
    s.tube([(2, 2, 6), (41, 41, 13)], GOLD, 3.8)
    for t in (-1, 1):
        feather = [(20, 20), (20, 34), (39, 52), (39, 38)]
        if t < 0:
            feather = [(v, u) for u, v in feather]
        s.cut(feather, SILVER, 8, 12, (30-t*3, 30+t*3, 17))
    _glint(s, -24, -24, 2, 10)
    s.jewel(33, 33, 15, 6, 6, GEM, 6)


def lucky_charm(s):
    # Open horseshoe, gilded caulks and a four-leaf charm on the nail.
    arc = [(34*cos(pi*.8+i*pi*1.4/18), 39*sin(pi*.8+i*pi*1.4/18), -2) for i in range(19)]
    s.tube(arc, SILVER, 10, 10)
    s.tube([(x, y, 7) for x, y, _ in arc], GOLD, 2.2, 6)
    for t in (-1, 1):
        _boss(s, _box(t*26, 27, 13, 8, 3), t*26, 27, 10, GOLD, 20)
        for x, y in [(34, 0), (26, -25)]:
            s.jewel(t*x, y, 8, 4, 4, STEEL, 6)
    s.tube([(0, 4, 3), (3, 21, 2), (14, 36, 3), (23, 41, 1)], GOLD, [3, 3, 2, .5])
    leaf = _mirror([(0, 4), (4, 8), (8, 7), (10, 4), (9, 0), (6, -5), (0, -11)])
    for i in range(4):
        a = i*pi/2+.32
        x, y = -13*sin(a), 13*cos(a)
        edge = _place(leaf, x, y, 1, a)
        _boss(s, edge, x, y, 10, GEM)
    s.jewel(0, 0, 8, 6, 6, GOLD)


def anti_crit(s):
    _sight(s)
    s.jewel(0, 0, -7, 14, 14, GOLD, 4)
    # A single broad cancellation stroke, with a cutting silver edge.
    bar = [(-47, -34), (-32, -46), (47, 34), (32, 46)]
    s.plate(bar, STEEL, 3, 10, 2.5, SILVER)
    s.cut(_place(bar, 0, 0, .85), GEM, 8, 11, (2, -2, 17))
    for t in (-1, 1):
        _ray(s, (t*21, -t*20), (t*43, -t*38), 4, 2, GOLD)
        s.jewel(31*t, 31*t, 11, 5, 5, SILVER, 4)


def power_punch(s):
    palm = [(-34, 19), (20, 21), (33, 3), (21, -27), (14, -36), (-21, -33), (-35, -8)]
    _boss(s, palm, -3, -6, 4, STEEL, 15)
    for i, top in enumerate((18, 27, 30, 25)):
        x = -28+i*16
        _boss(s, _box(x, top-15, 8, 15, 5), x, top-15, 10, h=13)
        s.jewel(x, top-9, 9, 4, 5, GOLD, 6)
    thumb = [(35, 9), (41, -2), (27, -21), (13, -26), (-9, -15), (-6, -5), (16, -4)]
    _boss(s, thumb, 19, -12, 14, h=13)
    _boss(s, _box(-3, -35, 25, 9, 3), -3, -35, 6, GOLD)
    s.jewel(-3, -35, 5, 11, 9, GEM, 4)
    for a, b in [((-34, 23), (-46, 42)), ((-10, 31), (-13, 52)),
                 ((19, 30), (37, 48)), ((30, 21), (50, 29))]:
        _ray(s, a, b, 5, 0, GEM)


def _coin(s, x, y, z, r):
    _boss(s, ellipse(x, y, r, r, 14), x, y, z, GOLD, 8)
    s.jewel(x, y, z-.4, r*.44, r*.6, GEM, 4)


def collectors_bounty(s):
    sack = _mirror([(0, 24), (13, 22), (32, 4), (39, -13), (37, -28),
                    (29, -38), (9, -43), (0, -42)])
    _boss(s, sack, 0, -11, 6, h=18)
    mouth = [(-11, 18), (-25, 39), (-9, 36), (-3, 46), (10, 36), (25, 42), (13, 18)]
    s.plate(mouth, SILVER, -9, 2, 1.8, GOLD)
    for t in (-1, 1):
        _ray(s, (t*7, 20), (t*14, 37), 4, 3)
        _ray(s, (t*10, 17), (t*25, -8), 4, 6, GOLD)
    for y in (19, 25):
        s.tube([(-16, y, 1), (0, y-1, 6), (16, y, 1)], GOLD, 3.4)
    _coin(s, 0, -12, 12, 19)
    _coin(s, 32, -28, 14, 15)
    _coin(s, -33, -34, 9, 13)
    _glint(s, 35, 9, 3, 10)


def special_delivery(s):
    # A winged parcel. The two ends of its bow are open loops.
    for t in (-1, 1):
        for i in range(3):
            blade(s, [(t*x, y-12*i, -4, w, h) for x, y, w, h in
                      [(18, -7, 6, 5), (34, 3, 8, 6), (45-i*2, 13, 5, 4),
                       (56-i*3, 28, .5, 1)]], SILVER)
        bow = [(t*x, y, 3) for x, y in [(1, 18), (7, 31), (18, 36), (24, 31), (22, 24), (13, 19)]]
        s.tube(bow, GOLD, 3.5, 6, True)
    s.plate(_box(0, -15, 26, 26, 5), SILVER, -10, 4, 2, GOLD)
    s.plate(_box(0, 10, 30, 8, 4), STEEL, -9, 8, 1.6, GOLD)
    s.plate(_box(0, -11, 6, 31, 3), GOLD, 2, 10, 1.3)
    s.jewel(0, 12, 9, 10, 10)
    s.jewel(14, -17, 4, 7, 10, GEM, 4)


def streamer_loot(s):
    # A lucky tier roll: the lid is kicked back by the rising cut stone.
    _boss(s, _box(0, 3, 37, 19, 6), 0, 3, -2, STEEL, 9)
    for t in (-1, 1):
        _ray(s, (t*17, 0), (t*32, 42), 6, 0, GOLD)
        _glint(s, t*42, 21, 2, 10)
    top = [(-22, 30), (-12, 41), (12, 41), (22, 30)]
    s.loft([[(x*k, y*k+(1-k)*7, z) for x, y in top+[(0, 7)]]
            for k, z in [(1, -1), (.93, 4), (.62, 11)]], GEM, [GOLD, GEM])
    _ray(s, (-20, 30), (20, 30), 3, 10, SILVER)
    body = [(-44, -4), (44, -4), (36, -42), (-36, -42)]
    _boss(s, body, 0, -22, 6, SILVER, 14)
    s.plate(_box(0, -5, 46, 5, 3), GOLD, -7, 8, 1.2)
    for sign in (-1, 1):
        s.plate(_box(25*sign, -23, 5, 18, 3), GOLD, 0, 8, 1.2, STEEL)
    s.jewel(0, -14, 7, 11, 13, GEM, 6)


def danger_close(s):
    _skull(s, 0, 0, 6, .8)
    for t in (-1, 1):
        # Two toothed jaws crush inward instead of forming a sight.
        jaw = [(t*x, y) for x, y in [(19, 44), (47, 33), (53, 0), (47, -33),
                                     (19, -44), (32, -19), (39, -23), (42, 0), (39, 23), (32, 19)]]
        s.plate(jaw, SILVER, -7, 3, 2, GOLD)
        s.cut([(t*48, 15), (t*48, -15), (t*21, 0)], GEM, 1, 5, (t*41, 0, 13))
        _ray(s, (0, t*50), (0, t*26), 7, 2, GOLD)


def eagle_eye(s):
    # A hooked raptor in profile. The long, open notch under the bill keeps
    # the beak distinct from the swept hackles at inventory scale.
    head = [(-48, 24), (-18, 38), (11, 37), (30, 18), (24, -3), (11, -23),
            (-9, -44), (-9, -28), (-34, -36), (-24, -17), (-48, -15), (-32, 6)]
    s.plate(head, SILVER, -11, 2, 2.2, GOLD)
    bill = [(18, 14), (38, 9), (50, -3), (51, -17), (44, -30),
            (39, -16), (26, -12), (11, -15)]
    _boss(s, bill, 38, -4, 8, GOLD, 14)
    _boss(s, [(-33, 18), (18, 10), (11, -8), (-5, -15), (-18, -6)], -5, 2, 7, STEEL)
    s.jewel(-2, 1, 5, 12, 12, GEM, 12)
    s.jewel(-2, 0, 13, 5, 6, STEEL)
    s.jewel(1, 3, 17, 2, 2, SILVER, 6)
    blade(s, [(-47, 30, 1, .5, 1), (-21, 23, 4, 9, 7), (3, 15, 8, 8, 6),
              (21, 9, 7, 5, 4), (29, 5, 6, .6, 1)], SILVER)
    _ray(s, (8, -12), (-31, -31), 6, 4)
    _ray(s, (-11, -9), (-46, -13), 5, 3, GOLD)


def mark_expert(s):
    # All four marks fan out of the same central hit: burn, cold, bleed, poison.
    blade(s, [(-6, 13, -2, 6, 5), (1, 25, 1, 14, 9), (-4, 39, 0, 7, 5),
              (4, 53, -2, .5, 1)], GOLD)
    _ray(s, (10, 17), (19, 40), 5, 0, GEM)
    for a in (-.85, 0, .85):
        _ray(s, (19, 0), (20+32*cos(a), 28*sin(a)), 7, 0)
    _drop(s, 0, -33, 5, .44)
    leaf = [(-10, 0), (-25, 16), (-51, 20), (-44, -6), (-30, -15)]
    s.cut(leaf, SILVER, -6, 1, (-32, 3, 11))
    _ray(s, (-12, 0), (-45, 15), 3, 7, GOLD)
    _ray(s, (-19, -7), (-44, -23), 5, 0, GEM)
    _boss(s, ellipse(0, 0, 19, 19, 12), 0, 0, 7, STEEL)
    s.jewel(0, 0, 5, 18, 18, GOLD, 4)
    s.jewel(0, 0, 15, 11, 11, GEM, 4)


def lingering_pain(s):
    # Barbed hourglass: the last drop is suspended in the lower bulb.
    for t in (-1, 1):
        _boss(s, _box(0, t*39, 34, 7, 3), 0, t*39, 8, GOLD, 14)
        bowl = [(t*x, t*y) for x, y in [(-26, 34), (26, 34), (17, 15), (0, -2), (-17, 15)]]
        _boss(s, bowl, 0, t*20, 4, STEEL, 12, SILVER)
        briar = [(t*x, t*y, -1) for x, y in [(27, 38), (37, 24), (39, 6), (32, -14), (28, -38)]]
        s.tube(briar, SILVER, [5, 4, 4, 3, 5])
        for y in (18, -4):
            _ray(s, (36*t, y*t), (50*t, (y+17)*t), 5, 0, GOLD)
    s.cut([(-17, 26), (17, 26), (0, 4)], GEM, 3, 6, (0, 20, 11))
    _drop(s, 0, -12, 11, .34)


def cold_steel(s):
    # Honed Steel is physical, not frost. Long silver bevel and whetting sparks.
    blade(s, [(-21, -20, 0, 12, 9), (-8, -9, 0, 14, 9), (17, 11, 0, 16, 10),
              (35, 31, 0, 11, 7), (44, 52, -1, .5, 1)], SILVER)
    s.tube([(-16, -10, 7), (1, 4, 7), (20, 20, 8), (33, 35, 5)], STEEL, [3, 3, 2, .5], 6)
    s.tube([(-44, -43, 0), (-21, -20, 0)], STEEL, 6)
    for a in (-43, -36, -29):
        s.tube([(a-4, a+5, 0), (a, a, 5), (a+5, a-4, 0)], GOLD, 2.6, 6)
    blade(s, [(-45, -1, 2, .6, 1), (-32, -9, 3, 6, 5), (-21, -20, 5, 8, 6),
              (-11, -32, 3, 6, 5), (-6, -46, 2, .5, 1)], GOLD)
    s.jewel(-21, -20, 9, 9, 9, GEM, 4)
    _boss(s, _box(-43, -43, 8, 8, 4), -43, -43, 8, SILVER, 15)
    s.jewel(-43, -43, 7, 5, 5, GEM, 6)
    _glint(s, 26, -4, 6, 14)
    _glint(s, -7, 26, 4, 8)
    _ray(s, (11, -13), (19, -34), 3, 0, GOLD)


def fire_mastery(s):
    # Broad, twisting tongues close around the hot inner coal.
    blade(s, [(-7, -40, -2, 10, 6), (-20, -17, 0, 20, 12), (-16, 7, 0, 17, 10),
              (2, 31, 0, 11, 8), (0, 54, -2, .5, 1)], SILVER)
    blade(s, [(1, -42, -3, 7, 4), (21, -24, 0, 17, 10), (27, -3, 1, 10, 7),
              (21, 22, -2, .5, 1)], GOLD)
    blade(s, [(-5, -42, 4, 6, 4), (0, -26, 7, 16, 9), (-3, -6, 7, 12, 8),
              (9, 18, 4, .5, 1)], GEM)
    blade(s, [(-15, -39, 1, 2, 2), (-34, -24, 1, 7, 6), (-42, -5, 1, 6, 4),
              (-40, 16, 0, .5, 1)], GOLD)
    blade(s, [(9, -42, -1, 1, 1), (28, -35, 1, 5, 4), (41, -20, 1, 6, 4),
              (43, -4, 0, .5, 1)], SILVER)
    _ray(s, (-29, 17), (-22, 38), 5, 1, GEM)
    _ray(s, (35, 5), (42, 30), 4, 1, GEM)
    _boss(s, [(0, -9), (8, -24), (9, -34), (5, -43), (-2, -46),
              (-9, -38), (-11, -30)], 0, -32, 17, GOLD, 12, SILVER)
    s.jewel(0, -31, 16, 6, 10, GEM, 6)


def ice_mastery(s):
    # Six cut prisms, each bifurcated, with open hexagonal interstices.
    for i in range(6):
        a = pi/2+i*pi/3
        def p(u, v):
            return u*cos(a)-v*sin(a), u*sin(a)+v*cos(a)
        s.cut([p(3, 0), p(27, 7), p(52, 0), p(27, -7)], SILVER,
              -7, 0, (*p(26, 0), 10))
        for t in (-1, 1):
            _ray(s, p(22, 0), p(40, t*14), 4.5, 1, GEM)
        _ray(s, p(8, 5), p(21, 12), 4, -2, GOLD)
        s.jewel(*p(27, 0), 8, 4.7, 4.7, GEM, 6)
        _ray(s, p(34, 0), p(51, 0), 2.5, 6, GOLD)
    _boss(s, ellipse(0, 0, 19, 19, 6), 0, 0, 8, SILVER)
    s.jewel(0, 0, 7, 14, 14, GEM, 6)


def nature_mastery(s):
    # Serrated leaf, gilded midrib and a venom pearl off the lower tooth.
    leaf = [(-25, -27), (-37, -6), (-36, 19), (-28, 13), (-25, 32),
            (-3, 40), (30, 49), (27, 20), (35, 26), (30, 0), (17, -12),
            (23, -15), (0, -27)]
    s.plate(leaf, SILVER, -9, 3, 2, GOLD)
    blade(s, [(-43, -46, 0, .7, 1), (-26, -26, 3, 5, 4), (-9, 2, 5, 7, 6),
              (6, 21, 5, 6, 5), (29, 47, 3, .5, 1)], GOLD)
    for a, b in [((-21, -14), (-30, 9)), ((-10, 3), (-18, 30)), ((2, 17), (0, 36)),
                 ((-20, -18), (14, -12)), ((-10, -2), (27, 9)), ((4, 18), (22, 30))]:
        _ray(s, a, b, 6, 4, GEM)
    _drop(s, 30, -26, 10, .47)


def flashover(s):
    # Fireballs fan upward through the victim; hot chips scatter below.
    for i in range(-2, 3):
        x, y = i*22, 52-7*i*i
        blade(s, [(i*8, -12, -6, 6, 4), (i*16, y*.32, -3, 12, 8),
                  (x-6, y*.69, -2, 7, 5), (x+3, y, -4, .6, 1)], GEM if i%2 else GOLD)
    for t in (-1, 1):
        _ray(s, (19*t, -12), (51*t, -20), 7, 0)
        _ray(s, (14*t, -23), (34*t, -45), 5, 0, GEM)
    _skull(s, 0, -12, 11, .8)
    _glint(s, 0, 9, 12, 10)


def cold_snap(s):
    # Crystals splinter out at uneven lengths around a frozen death's head.
    for i in range(9):
        a = pi/2+i*tau/9
        r = 54 if i in (0, 2, 3, 5, 7) else 41
        prism = [(12, 0), (29, -10), (r-8, -7), (r, 5), (30, 10)]
        s.cut(_place(prism, angle=a), GEM if i%2 else SILVER, -9, -1,
              (30*cos(a), 30*sin(a), 9), SILVER)
        _ray(s, (26*cos(a+.35), 26*sin(a+.35)),
             (44*cos(a+.4), 44*sin(a+.4)), 3.8, -3, GOLD)
    _skull(s, 0, 0, 11, .72)
    s.jewel(0, 15, 10, 7, 11, GEM, 4)


def rootburst(s):
    # Thorny roots spring from a split trunk and curl around the skull.
    for t in (-1, 1):
        blade(s, [(t*x, y, z, w, h) for x, y, z, w, h in
                  [(3, -28, -2, 10, 6), (24, -16, -1, 10, 7), (36, 8, 0, 7, 5),
                   (32, 27, -1, 5, 4), (42, 47, -3, .6, 1)]], GOLD)
        blade(s, [(t*x, y, -2, w, h) for x, y, w, h in
                  [(2, -24, 7, 5), (19, -31, 8, 6), (37, -30, 5, 4), (52, -42, .6, 1)]], SILVER)
        _ray(s, (6*t, -26), (14*t, -49), 6, 0, GOLD)
        _ray(s, (34*t, 7), (53*t, 23), 6, 2, GEM)
        _ray(s, (29*t, -7), (51*t, -10), 5, 0)
        _ray(s, (12*t, 15), (17*t, 46), 9, 1, GEM)
    _skull(s, 0, 0, 10, .77)
    _drop(s, 0, 20, 14, .24)


RECIPES = {
    'stamina_on_kill': stamina_on_kill,
    'deep_reserves': deep_reserves,
    'victors_breath': victors_breath,
    'efficient_attacks': efficient_attacks,
    'efficient_abilities': efficient_abilities,
    'efficient_skill': efficient_skill,
    'heal_on_kill': heal_on_kill,
    'heal_on_hit': heal_on_hit,
    'vitality': vitality,
    'thick_blood': thick_blood,
    'fortified_plate': fortified_plate,
    'field_dressing': field_dressing,
    'blood_high': blood_high,
    'regenerator': regenerator,
    'hard_target': hard_target,
    'speed_demon': speed_demon,
    'crit_sharpshooter': crit_sharpshooter,
    'lucky_charm': lucky_charm,
    'anti_crit': anti_crit,
    'power_punch': power_punch,
    'collectors_bounty': collectors_bounty,
    'special_delivery': special_delivery,
    'streamer_loot': streamer_loot,
    'danger_close': danger_close,
    'eagle_eye': eagle_eye,
    'mark_expert': mark_expert,
    'lingering_pain': lingering_pain,
    'cold_steel': cold_steel,
    'fire_mastery': fire_mastery,
    'ice_mastery': ice_mastery,
    'nature_mastery': nature_mastery,
    'flashover': flashover,
    'cold_snap': cold_snap,
    'rootburst': rootburst,
}

TINTS = {
    'stamina_on_kill': 'a7f24d',
    'deep_reserves': '38efcc',
    'victors_breath': '8eff81',
    'efficient_attacks': 'c3f261',
    'efficient_abilities': '68fac3',
    'efficient_skill': '63ecff',
    'heal_on_kill': 'ff4559',
    'heal_on_hit': 'ff6572',
    'vitality': 'ff314a',
    'thick_blood': 'e72450',
    'fortified_plate': 'ff566a',
    'field_dressing': 'fa4046',
    'blood_high': 'ff3039',
    'regenerator': '6dfa9e',
    'hard_target': '67c5ff',
    'speed_demon': 'ff7036',
    'crit_sharpshooter': 'ff572e',
    'lucky_charm': '5feb76',
    'anti_crit': 'ff3246',
    'power_punch': 'ffa534',
    'collectors_bounty': 'ffb42a',
    'special_delivery': 'fb5875',
    'streamer_loot': 'cf82ff',
    'danger_close': 'ff4931',
    'eagle_eye': 'ffc337',
    'mark_expert': 'cf76ff',
    'lingering_pain': 'f43f75',
    'cold_steel': 'fff0a6',
    'fire_mastery': 'ff5c1c',
    'ice_mastery': '58dafa',
    'nature_mastery': '73ee52',
    'flashover': 'ff511b',
    'cold_snap': '6ddaff',
    'rootburst': '94ea41',
}
