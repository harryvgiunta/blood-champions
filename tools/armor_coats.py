"""Headwear, mantles and body patterns for the four Ranger outfits."""
from math import cos, sin, pi, tau, sqrt

from mathutils import Vector

from armor_cut import SIDES, arm, hood, lerp, profile, roundel, smooth, spine


def samples(a, b, n):
    return [lerp(a, b, i/n) for i in range(n+1)]


def seal(c, bind, center, normal, size, stone='cloth'):
    # A lozenge in a double bezel. Keep the ruby independent of the metal
    # finish so it can take the wearer's field dye.
    n = Vector(normal).normalized()
    p = Vector(center)
    c.stud('brass', bind, p, n, size, 1.32, 4, size*.31)
    c.stud('leather_dark', bind, p + n*size*.22, n, size*.76, 1.32, 4, size*.23)
    c.stud(stone, bind, p + n*size*.4, n, size*.54, 1.35, 4, size*.32)


def sallet(c):
    # Sallet swept into a rear beak. The brow comes down at the temples,
    # well outside the eye line; the cheek below the eye stays open.
    def shell(t, h):
        front = cos(t)
        edge = 1700 + 59*front - 38*max(0, -front) + 10*cos(2*t)
        k = cos(h*pi*.493)
        flute = (1 + .035*cos(10*t)*sin(pi*h)) * k
        return roundel(t, lerp(edge, 1854, sin(h*pi*.5)), 119*flute,
                       (139-12*front)*flute, -15 - 12*h)
    c.sweep('plate_dark', 'Head', [0, .05, .17, .32, .48, .64, .8, .95, 1], shell, n=40)
    c.stud('brass', 'Head', (0, 1853, -27), (0, 1, 0), 6)
    for i in range(-4, 6):
        t = i*tau/10
        path = [shell(t, h) for h in (.07, .17, .32, .48, .64, .8, .95)]
        c.cord('steel_edge', 'Head', path, [5, 5, 5, 4, 3, 2, 1])
    # A steel comb with a swept, red horsehair fin in its socket.
    comb = [(112, 1774, 1785), (93, 1800, 1832), (55, 1833, 1880),
            (5, 1846, 1904), (-50, 1846, 1908), (-103, 1827, 1891),
            (-146, 1782, 1861), (-172, 1745, 1812)]
    for s, _ in SIDES:
        c.panel('cloth', 'Head', [[(s*x, lerp(lo, hi, k), z) for z, lo, hi in comb]
                                  for k, x in [(0, 8), (.5, 11), (1, .8)]], flip=s < 0)
        c.cord('brass', 'Head', [(s*9, lo+8, z) for z, lo, _ in comb], 4)
    for drop, reach in [(49, 11), (12, 7)]:
        def tail(t, k):
            p = shell(t, 0)
            flare = sin((t-1.16)*pi/(tau-2.32))
            return p + Vector((sin(t)*(6+3*k), 10-k*(18+drop*flare),
                               cos(t)*(6+reach*k)))
        c.sweep('plate' if drop > 20 else 'plate_dark', 'Head', [1, .92, .46, 0],
                tail, n=24, arc=(1.16, tau-1.16))
        c.cord('brass', 'Head', [tail(t, 1) for t in samples(1.16, tau-1.16, 24)], 3)
    def visor(t, k):
        p = shell(t, 0)
        v = max(0, cos(t))**4
        return p + Vector(((7+6*k)*sin(t), k*(24+8*v)-22*v-9,
                           (7 + 7*k + 17*v)*cos(t)))
    c.sweep('plate', 'Head', [0, .08, .32, .94, 1], visor, n=22, arc=(-1.69, 1.69))
    for k in (0, 1):
        c.cord('brass', 'Head', [visor(t, k) for t in samples(-1.69, 1.69, 22)], 3.2)
    for s, _ in SIDES:
        for t in (.52, .92, 1.27, 1.56):
            c.stud('brass', 'Head', visor(s*t, .5), (s*sin(t), 0, cos(t)), 12 if t > 1.5 else 5)
    seal(c, 'Head', visor(0, .5), (0, 0, 1), 19)


def cowl(c, kind):
    # The leather hood keeps its fitted Quaternius crown under a broad
    # scalloped storm collar. The other two have a continuous face opening.
    mail = kind == 'mail'
    hide = kind == 'leather'
    main = 'leather' if hide else kind
    if hide:
        # Fitted central gusset follows the original peaked hood from the
        # bill, over the crown, down to the point between the shoulders.
        ridge = [(1789, 147, 56), (1827, 139, 58), (1858, 80, 62), (1874, 16, 60),
                 (1870, -69, 56), (1843, -145, 53), (1794, -186, 54),
                 (1704, -188, 56), (1610, -201, 74), (1542, -188, 89)]
        def gusset(u, row):
            y, z, w = row
            return (u*w, y - 17*u*u, z*(1-.12*u*u))
        c.sweep('leather_dark', 'Head', ridge, gusset, n=8, arc=(-1, 1))
        for s, _ in SIDES:
            c.cord('leather', 'Head', [gusset(s*.9, r) for r in ridge], 6)
            for r in ridge[1:9:2]:
                c.stud('brass', 'Head', gusset(s*.7, r), (s*.36, (r[0]-1720)/150, r[1]/160), 5)
        seal(c, 'Head', (0, 1810, 145), (0, .25, 1), 16, 'leather')
        return
    else:
        # y, half width/depth, centre and half angle of the face opening.
        # Fitted dark-fantasy draped cowl for cloth: hugs the skull naturally with
        # a shadowed brow arch and a seamless draped rear fold — zero ballooning.
        rows = ([(1498, 152, 145, -22, .1), (1536, 123, 122, -19, .1),
                 (1582, 108, 119, -13, .4), (1620, 105, 115, -12, .78),
                 (1690, 105, 118, -11, .91), (1726, 102, 112, -10, .69),
                 (1740, 97, 110, -8, .35), (1746, 96, 108, -8, .015)] if mail else
                [(1480, 154, 146, -24, .12), (1528, 134, 128, -22, .22),
                 (1574, 116, 120, -17, .48), (1618, 108, 120, -13, .84),
                 (1684, 109, 124, -13, .94), (1742, 108, 125, -14, .80),
                 (1782, 103, 123, -15, .48), (1804, 96, 118, -16, .018)])
        def cloth(u, row):
            y, w, d, z, gap = row
            t = pi + (pi-gap)*u
            fold = (1.9 if mail else 3.4)*sin(t*11 + y*.012) * smooth(1765, 1515, y)
            back = max(0., -cos(t)) ** 2
            # Subtle rear drape depth that peaks mid-occiput and smoothly rejoins the crown.
            drape_d = 0. if mail else 14.*back*sin(pi*smooth(1520, 1804, y))
            return roundel(t, y, w+fold, d+fold+drape_d, z)
        c.sweep(main, hood, rows, cloth, n=32, arc=(-1, 1))
        for s, _ in SIDES:
            path = [cloth(s, row) for row in rows]
            c.cord('leather_dark' if mail else 'cloth_dark', hood, path, 10 if mail else 6.0, 8)
            c.cord('brass', hood, [p + Vector((0, 0, 9 if mail else 5.5)) for p in path], 3 if mail else 1.8)
        if mail:
            c.rings('mail', 'Head', [(1743, 97, 110, -8), (1765, 90, 99, -9),
                                     (1798, 66, 77, -12), (1818, 31, 40, -14), (1821, 3, 4, -14)])
            c.rings('plate_dark', 'Head', [(1732, 110, 118, -9), (1740, 111, 121, -9),
                                            (1766, 102, 116, -9), (1770, 93, 107, -9)])
            c.rings('trim', 'Head', [(1739, 113, 124, -9), (1757, 107, 120, -9)])
            for i in range(14):
                t = i*tau/14
                c.stud('brass', 'Head', roundel(t, 1748, 111, 123, -9), (sin(t), 0, cos(t)), 5)
            seal(c, 'Head', (0, 1747, 115), (0, 0, 1), 18, 'plate')
        else:
            # Seamless fitted dome matching the exact top row (1804, 96, 118, -16)
            # with a clean gentle taper toward the back of the crown (zero slit!).
            c.rings('cloth', 'Head', [(1802, 97, 119, -16), (1818, 86, 108, -22),
                                       (1830, 64, 86, -32), (1836, 36, 54, -44),
                                       (1836, 12, 22, -56), (1834, 2, 4, -64)])
            c.cord('cloth_dark', 'Head', [(0, 1804, 102), (0, 1824, 68), (0, 1836, 14),
                                          (0, 1835, -42), (0, 1812, -104), (0, 1756, -138),
                                          (0, 1686, -142)], [2.8, 2.6, 2.5, 2.5, 2.6, 2.4, 2.0])
            seal(c, 'Head', (0, 1802, 104), (0, .18, 1), 10)
    mantle(c, kind)


def mantle(c, kind):
    mail = kind == 'mail'
    hide = kind == 'leather'
    main = 'leather' if hide else kind
    border = 'leather_dark' if hide else 'trim'
    # Mantle hem rides up over each shoulder. Three overlapping leaves for
    # leather, cleanly stepped ragged layers for cloth, a short round mail standard.
    layers = 3 if hide else 2 if not mail else 1
    for row in range(layers):
        def drape(t, v):
            a = abs(sin(t))
            rag = (abs(sin(9*t + row*1.7))**1.6 * 36 + abs(cos(15*t - row*2.1))**2 * 22) if (not hide and not mail) else 0
            peak = abs(cos((5 if hide else 7)*t))**3
            y = (1466 if mail else 1418 if not hide else 1436) + (37 if hide else 38)*row + a**2*74
            y -= (14 if mail else 40 if hide else 42)*peak*(1-a*.75) + rag*(1-v)
            y += 12*sin(3*t + row) if not mail else 0
            # Keep upper ragged layer strictly outside the lower layer (zero z-overlap).
            w = (190 if mail else 222 if not hide else 231) + (row*9 if (not hide and not mail) else -row*15)
            d = (168 if mail else 182 if not hide else 190) + (row*8 if (not hide and not mail) else -row*7)
            fold = (6 if (not hide and not mail) else 5)*cos(12*t + row)*v
            return roundel(t, lerp(y, 1578+row*6, v), lerp(w, 106+row*7, v)+fold,
                           lerp(d, 118+row*7, v)+fold, -22)
        c.sweep(main if row != 1 else 'leather_dark' if hide else 'cloth_dark', hood,
                [0, .1, .27, .55, .8, 1], drape, n=56)
        if hide or mail or row == 0:
            c.sweep('cloth_dark' if (not hide and not mail) else border, hood, [0, .10],
                    lambda t, v: drape(t, v) + Vector((sin(t)*3, 2, cos(t)*3)), n=56)
        if hide:
            for i in range(10):
                t = i*tau/10
                c.stud('brass', hood, drape(t, .12), (sin(t), .3, cos(t)), 6)
    seal(c, hood, (0, 1501, 146 if not mail else 123), (0, .2, 1), 18 if not mail else 23, 'leather' if hide else 'cloth')


def head(c, kind):
    if kind == 'plate':
        sallet(c)
    else:
        cowl(c, kind)


# Tables are (height, half breadth, half depth, centre Z) in the T pose.
TORSO = [(909, 188, 142, -31), (980, 185, 140, -29), (1050, 174, 132, -18),
         (1120, 155, 118, -10), (1180, 154, 119, -6), (1250, 168, 128, -5),
         (1340, 192, 151, -5), (1400, 202, 155, -12), (1450, 206, 147, -21),
         (1494, 204, 131, -29), (1522, 180, 112, -33), (1550, 105, 87, -30)]


def trunk(kind, t, y, offset=0):
    w, d, z = profile(TORSO, y)
    if kind == 'plate':
        offset += 9 + 6*cos(t*12)*smooth(1120, 1370, y)*smooth(1545, 1440, y)
        d += 11*abs(cos(t))**12
    if kind == 'cloth':
        offset += 5*sin(14*t+y*.009) + 3*sin(26*t-y*.012)
    if kind == 'leather':
        offset += 6
    return roundel(t, y, w+offset, d+offset, z)


def belt(c, kind):
    if kind == 'leather':
        return  # two original belt meshes
    y = 1080 if kind == 'plate' else 1060
    def girdle(t, h):
        return trunk(kind, t, y+h+12*sin(t+.25), 22 - abs(h)*.17)
    c.sweep('leather_dark', spine, [-36, -30, -21, 0, 24, 30, 36], girdle)
    c.sweep('trim' if kind == 'cloth' else 'leather', spine, [-20, 0, 20],
            lambda t, h: girdle(t, h)+Vector((sin(t)*2, 0, cos(t)*2)))
    for s, _ in SIDES:
        for t in (.38, .64, .9, 1.35, 1.9, 2.55):
            c.stud('brass', spine, girdle(s*t, 0), (sin(s*t), 0, cos(t)), 6)
    seal(c, spine, girdle(0, 0), (0, 0, 1), 37, 'plate_dark' if kind != 'cloth' else 'cloth')


def harness(c, kind):
    # Diagonal baldric, buckled clear of the livery's central field.
    for front in (True, False):
        def strap(u, y):
            x = lerp(-145, 138, (y-1100)/410) + u*26
            w = profile(TORSO, y)[0]
            t = x / (w+17)
            a = (1 if front else -1)*sqrt(max(.01, 1-t*t))
            _, d, z = profile(TORSO, y)
            return Vector((x, y, z + a*(d + (30 if kind == 'leather' and 1110 <= y < 1250 else 16))))
        ys = [1090, 1115, 1150, 1200, 1246, 1265, 1300, 1340, 1380, 1420, 1470, 1510, 1526]
        c.sweep('leather_dark', spine, ys, strap, n=4, arc=(-1, 1), flip=not front)
        for s, _ in SIDES:
            c.cord('leather', spine, [strap(s*.87, y) for y in ys], 4)
            for y in (1212, 1265, 1320, 1376, 1435):
                c.stud('brass', spine, strap(s*.68, y), (0, 0, 1 if front else -1), 4)
        if front:
            seal(c, spine, strap(0, 1380), (0, 0, 1), 27, 'plate' if kind == 'mail' else 'leather')


def cuirass(c):
    # Blackened steel inside, fluted pale steel outside. Small radiused
    # steps at the lower edges of the plates catch a moving rim light.
    for i in range(3):
        def lame(t, v):
            y = 892 + 56*i + v*82 - (1-v)*19*abs(cos(3*t))
            return trunk('plate', t, y, 8 + (1-v)*17 + 4*sin(v*pi))
        c.sweep('plate' if i % 2 == 0 else 'plate_dark', 'pelvis', [0, .05, .52, .9, 1], lame)
        c.sweep('trim', 'pelvis', [0, .19], lambda t, v: lame(t, v)+Vector((3*sin(t), 0, 3*cos(t))))
    for i in range(2):
        def breast(t, v):
            start = (1118 if i == 0 else 1208) + (69 if i else 19)*abs(sin(t))
            top = (1270 if i == 0 else 1520) - 20*abs(cos(t))
            return trunk('plate', t, lerp(start, top, v), 5 + (1-v)*(10+6*i))
        c.sweep('plate' if i else 'plate_dark', spine, [0, .03, .15, .33, .5, .66, .8, .94, 1], breast, n=48)
        c.cord('brass', spine, [breast(t, 0) for t in samples(-pi, pi, 48)[:-1]], 5, closed=True)
        if i:
            # Flared vanes in relief on both breast and back, centred on the
            # ruby. Each narrows to its tip rather than ending in a bar.
            for center in (0, pi):
                for s, _ in SIDES:
                    for j in range(3):
                        pts = [breast(center+s*u*(.73+.12*j), .36-.09*j + (.48-.02*j)*u**.7)
                               for u in samples(.04, 1, 10)]
                        c.cord('brass', spine, pts, [7, 8, 8, 8, 7, 6, 5, 5, 4, 2, .7])
                seal(c, spine, breast(center, .32), (0, 0, cos(center)), 34)
    c.rings('plate_dark', spine, [(1464, 180, 154, -24), (1476, 181, 155, -24),
                                   (1519, 139, 133, -26), (1550, 109, 107, -28), (1573, 102, 103, -25)])
    c.rings('trim', spine, [(1545, 116, 114, -28), (1573, 106, 107, -25)])


def shoulder(c, kind, sign, side):
    plate, mail = kind == 'plate', kind == 'mail'
    binding = arm(side)
    # The nested shoulder caps sit along the *arm* axis, not the torso.
    # As the arm falls from a T, their outer rims become the bottom edges.
    for i in reversed(range(3 if plate or kind == 'leather' else 2)):
        if kind == 'leather' and sign < 0 and i > 0:
            continue
        length = 117 if plate else 107
        def cap(t, v):
            a = max(0., sin(t))
            x = 151 + 44*i + v*(length + 25*a**4 + 7*cos(6*t))
            r = (135 if plate else 112) - 11*i + 9*a + 7*sin(v*pi) - 44*(1-v)**4
            if kind == 'leather' and sign > 0:
                r += 15
            if plate:
                r += 5*cos(8*t)*sin(pi*v)
            return Vector((sign*x, 1454 + sin(t)*r, -63 + cos(t)*r*.95))
        arc = (-.28, pi+.28)
        base = 'plate' if plate else 'cloth' if kind == 'cloth' else 'leather'
        surface = (base+'_dark') if i % 2 else base
        c.sweep(surface, binding, [0, .09, .26, .45, .67, .88, 1], cap, n=24, arc=arc, flip=sign > 0)
        lip = 'brass' if plate else 'leather_dark'
        c.cord(lip, binding, [cap(t, 1) for t in samples(*arc, 24)], 5)
        if mail or kind == 'cloth':
            c.sweep('trim', binding, [.8, .94], lambda t, v: cap(t, v)+Vector((0, sin(t)*3, cos(t)*3)),
                    n=24, arc=arc, flip=sign > 0)
        for t in (.02, .6, 1.57, 2.54, 3.12):
            c.stud('brass', binding, cap(t, .85), (0, sin(t), cos(t)), 5.5 if not plate else 7)
    if plate:
        seal(c, binding, (sign*238, 1605, -63), (0, 1, 0), 28, 'plate_dark')


def sleeves(c, kind, sign, side):
    bind = arm(side)
    measurements = [(135, 75, 1456), (192, 92, 1452), (239, 94, 1448),
                    (313, 84, 1435), (390, 70, 1433), (446, 68, 1444),
                    (489, 79, 1444), (542, 71, 1442), (595, 61, 1448),
                    (657, 48, 1450), (685, 44, 1451)]
    def sleeve(t, x, add=0):
        radius, y = profile(measurements, x)
        r = radius+add
        if kind == 'cloth':
            r += 5*cos(t*10+x*.011) + 7*sin(.022*x)**2 + 16*smooth(363, 540, x)*smooth(575, 530, x)
        return Vector((sign*x, y+sin(t)*r, -69+cos(t)*r*.92))
    base = 'mail' if kind == 'plate' else kind
    levels = [row[0] for row in measurements]
    if kind == 'cloth':
        levels = sorted(levels + [347, 416, 504, 550, 559, 564, 580])
    c.sweep(base, bind, levels, sleeve, n=24, flip=sign > 0)
    if kind == 'plate':
        for low, high in [(280, 405), (468, 587)]:
            c.sweep('plate_dark', bind, [low, low+10, (low+high)/2, high-7, high],
                    lambda t, x: sleeve(t, x, 5+6*cos(8*t)), n=24, flip=sign > 0)
        c.sweep('plate', bind, [385, 402, 442, 461, 489],
                lambda t, x: sleeve(t, x, 10+14*sin(pi*(x-385)/104)), n=20, flip=sign > 0)
    for x in ([410, 534] if kind == 'cloth' else [372, 517]):
        c.sweep('trim' if kind != 'mail' else 'leather_dark', bind, [x-11, x, x+11],
                lambda t, h: sleeve(t, h, 15 if kind == 'plate' else 5), n=24, flip=sign > 0)


def chest(c, kind):
    if kind != 'leather':
        c.sweep('plate_dark' if kind == 'plate' else kind, spine, [row[0] for row in TORSO],
                lambda t, y: trunk(kind, t, y), n=48)
        # A short articulated neck bridges the head mesh, including when no
        # head piece is worn. All outfits end at the same waist seam.
        c.rings('cloth_dark' if kind == 'cloth' else 'mail', hood,
                [(1510, 116, 110, -29), (1547, 107, 101, -29), (1563, 92, 90, -26), (1592, 62, 68, -14)])
    if kind == 'plate':
        cuirass(c)
    elif kind == 'cloth':
        for s, _ in SIDES:
            for center in (0, pi):
                def stole(u, y):
                    angle = center + s*(.12 + .49*smooth(1150, 1510, y)) + u*.112
                    return trunk(kind, angle, y, 9)
                c.panel('trim', spine, [[stole(u, y) for y in samples(935, 1510, 20)]
                                         for u in samples(1, -1, 4)])
        for y in (1176, 1250, 1324):
            seal(c, spine, trunk(kind, 0, y, 5), (0, 0, 1), 13, 'leather_dark')
    else:
        if kind == 'leather':
            # Anchor the storm collar to the coat, not to the turning head.
            mantle(c, kind)
            # Three scalloped courses leave the original belts and side
            # gussets visible below a sleeveless brigandine.
            for i in range(3):
                c.sweep('leather' if i != 1 else 'leather_dark', spine, [0, .14, .6, 1],
                        lambda t, v: trunk(kind, t, 1258+63*i+100*v-22*abs(cos(7*t))*(1-v), 12-10*v), n=56)
                for j in range(14):
                    t = pi*j/7
                    c.stud('brass', spine, trunk(kind, t, 1252+63*i, 11), (sin(t), 0, cos(t)), 5)
        else:
            c.sweep('trim', spine, [911, 941], lambda t, y: trunk(kind, t, y, 5))
        harness(c, kind)
    belt(c, kind)
    for sign, side in SIDES:
        if kind != 'leather':
            sleeves(c, kind, sign, side)
        shoulder(c, kind, sign, side)
