"""Regalia, travelling charms and the ten bargains. Portal relief coordinates."""
from math import cos, radians, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_rewards import blade


def _place(s, start, angle, x=0, y=0, z=0):
    """Set a completed group, including its chased edges, into the relief."""
    c, t = cos(radians(angle)), sin(radians(angle))
    s.bm.verts.ensure_lookup_table()
    for i in range(start, len(s.bm.verts)):
        v = s.bm.verts[i]
        a, b, d = v.co
        v.co = x + c*a - t*b, y + t*a + c*b, z + d


def _lozenge(s, x, y, z, w, h, metal=GEM):
    s.cut([(x-w, y), (x, y+h), (x+w, y), (x, y-h)], metal,
          z-3, z, (x, y+.12*h, z + .72*min(w, h)))


def _mint(s, outline, x, y, z, height, metal=SILVER, inset=.82):
    """Struck relief with a bright bevel and a narrow, dark undercut."""
    s.loft([[(x+k*a, y+k*b, z+height*d) for a, b in outline]
            for k, d in ((.91, 0), (1, .25), (1, .51), (inset, .86), (inset*.75, 1))],
           metal, [STEEL, GOLD, SILVER if metal == GOLD else GOLD, metal])


def _heart(s, x, y, z, r):
    half = [(0, .43), (.29, .78), (.65, .81), (.92, .58), (1, .24),
            (.9, -.11), (.57, -.55), (0, -1.1)]
    edge = half + [(-a, b) for a, b in half[-2:0:-1]]
    _mint(s, [(a*r, b*r) for a, b in edge], x, y, z, .59*r, GEM)


def _turned(s, x, z, sections, n=14, aspect=.48):
    """Raise a hollowware profile; each station names the finish above it."""
    rings = [[(a, y, b) for a, b in ellipse(x, z, r, aspect*r, n)] for y, r, _ in sections]
    s.loft(rings, sections[-1][2], [m for _, _, m in sections[:-1]])


def _shank(s, x, y, rx, ry, w, metal=SILVER, flare=0, n=26):
    # Inside wall, gold lips and a broad peaked face. Widen the two shoulders
    # towards the stone rather than mounting a flat emblem on a circular wire.
    section = [(-1, -4), (-.76, -7), (.72, -7), (1, -4), (1, 1),
               (.73, 4), (.49, 4), (.06, 7), (-.65, 5), (-1, 2)]
    finish = [STEEL, metal, GOLD, STEEL, GOLD, STEEL, metal, metal, GOLD, STEEL]
    rows = []
    for i in range(n):
        a = tau*i/n
        u, v = cos(a), sin(a)
        width = w*(1 + flare*v)
        rows.append([s.bm.verts.new((x+(rx+k*width)*u, y+(ry+k*width)*v, z-3))
                     for k, z in section])
    for j, row in enumerate(rows):
        prev = rows[j-1]
        for i, m in enumerate(finish):
            k = (i+1) % len(section)
            s.face((prev[i], prev[k], row[k], row[i]), m)


def _bail(s, y):
    for side in (-1, 1):
        s.tube([(side*a, y+b, -6) for a, b in [(4, 0), (18, 6), (30, 16), (39, 29)]],
               GOLD, [3, 4, 4.5, 2], 7)
        s.jewel(side*26, y+13, -5, 5.5, 5.5, SILVER)
    s.tube([(a, b, -2) for a, b in ellipse(0, y, 9, 13, 16)], SILVER, 3.7, 7, True)
    s.jewel(0, y-10, 0, 9, 7)


def _coral(s):
    # A second pearl budding beside the first, in a stand of branching coral.
    _bail(s, 20)
    s.tube([(0, 10, -4), (-5, -4, -3), (1, -22, -5), (-3, -37, -5)], GOLD, [6, 8, 9, 5])
    for side in (-1, 1):
        def branch(path, radii):
            s.tube([(side*x, y+side*x*.13, d) for x, y, d in path], GEM, radii, 7)
        branch([(0,-35,-5), (16,-30,-3), (26,-19,-2), (26,2,0), (34,12,0)], [8,9,7,5,2])
        branch([(25,-13,-1), (38,-9,1), (44,0,1)], [6,5,2])
        branch([(27,-5,0), (17,3,1), (16,14,1)], [5,4,1.8])
        for x, y in [(34,12), (44,0), (16,14)]:
            s.jewel(side*x, y+side*x*.13, 0, 3.7, 4, GOLD, 6)
    s.jewel(-6, -16, -1, 16, 16, SILVER, 12)
    s.jewel(13, -27, 3, 10, 10, SILVER, 10)
    _lozenge(s, -3, -37, 2, 8, 13)


def _adrenaline(s):
    _bail(s, 20)
    _heart(s, 0, -11, -10, 41)
    # A sharply raised pulse across the heart, falling into a lightning tip.
    path = [(-46,-10), (-23,-10), (-13,9), (-4,-17), (9,21), (20,-6),
            (40,-6), (36,-15), (14,-15), (10,-5), (-6,-42), (-16,-11), (-19,-18), (-41,-18)]
    s.plate(path, SILVER, 6, 16, 1.6, GOLD)
    s.jewel(-30, -14, 14, 4.7, 4.7)
    s.jewel(28, -10, 15, 4.7, 4.7)


def _defense(s):
    _shank(s, 0, -10, 33, 33, 8, flare=.33)
    shield = [(0,25), (17,18), (33,16), (29,-5), (21,-19), (0,-34),
              (-21,-19), (-29,-5), (-33,16), (-17,18)]
    _mint(s, shield, 0, 22, -4, 13, STEEL)
    s.cut([(x*.77, 22+y*.77) for x, y in shield], SILVER, 6, 10, (0, 22, 18))
    _lozenge(s, 0, 23, 17, 10, 16)
    for side in (-1, 1):
        s.jewel(32*side, -6, 2, 5, 6)
    _place(s, 0, -18)


def _turbo(s):
    # Ratcheting impeller: each tooth chases the next around the open bore.
    _shank(s, 0, 0, 26, 26, 8, STEEL)
    for i in range(6):
        start = len(s.bm.verts)
        blade(s, [(-9,21,1,4,3), (-3,31,2,9,7), (10,39,2,9,6),
                  (24,41,3,5,4), (33,38,2,.7,1)], SILVER)
        s.cut([(-12,21), (-5,34), (6,38), (2,27)], GEM, 2, 7, (-3,29,12))
        _place(s, start, 60*i-14)


def _skull(s, x, y, z, k):
    outline = [(-16,0), (-16,9), (-11,16), (0,19), (11,16), (16,9),
               (16,0), (13,-7), (8,-9), (7,-16), (-7,-16), (-8,-9), (-13,-7)]
    _mint(s, [(a*k, b*k) for a, b in outline], x, y, z, 10*k)
    for t in (-1, 1):
        s.cut([(x+t*k*a, y+b*k) for a,b in [(2,3), (13,8), (12,-1), (6,-4), (3,-2)]],
              STEEL, z+6*k, z+10.3*k, (x+t*8*k,y+2*k,z+11*k), STEEL)
        s.jewel(x+t*7*k, y+1*k, z+10.7*k, 3*k, 2.4*k, GEM, 6)
    _lozenge(s, x, y-6*k, z+10.2*k, 2.5*k, 4*k, STEEL)
    for a in (-4, 0, 4):
        _lozenge(s, x+a*k, y-13*k, z+10*k, 1.9*k, 4.6*k, SILVER)


def _fury(s):
    _shank(s, 0, -15, 34, 30, 8, STEEL, .25)
    for t in (-1, 1):
        blade(s, [(t*14,17,0,7,4), (t*31,19,2,11,8), (t*39,29,2,8,5),
                  (t*40,41,1,4,3), (t*36,51,0,.6,.8)], SILVER)
        blade(s, [(t*36,-15,2,7,5), (t*45,-7,2,5,4), (t*49,6,2,.6,.8)], GEM)
    _skull(s, 0, 14, 0, 1.35)
    _lozenge(s, 0, 32, 13, 6, 10)


def _precision(s):
    # A gem suspended at the convergence of four tapered jaws.
    _shank(s, 0, 0, 32, 32, 6)
    for i in range(4):
        start = len(s.bm.verts)
        s.cut([(-9,34), (0,52), (9,34), (0,10)], STEEL, -7, 4, (0,32,11))
        _lozenge(s, 0, 30, 10, 4, 15, SILVER)
        s.jewel(23, 23, 2, 4.7, 4.7)
        _place(s, start, i*90)
    s.ring(0, 0, 0, 12, 2.2, GOLD, 16)
    s.jewel(0, 0, -3, 10.5, 10.5)


def _fire(s):
    _shank(s, 0, -20, 31, 24, 7, GOLD, .28)
    # Split tongues curve back into one another above the hot core.
    for path, metal in [([(-9,-5,1,8,5), (-23,6,1,12,7), (-22,22,0,7,5), (-31,35,0,.7,1)], SILVER),
                        ([(10,-4,0,7,5), (25,6,1,13,7), (34,24,0,6,4), (32,37,0,.6,1)], GOLD),
                        ([(1,-10,1,9,6), (5,7,2,17,10), (-5,24,3,13,8), (-3,42,0,7,5), (7,53,0,.6,1)], GEM),
                        ([(-4,-10,6,5,3), (1,2,9,9,5), (0,14,10,5,3), (12,29,4,.5,.8)], SILVER)]:
        blade(s, path, metal)
    s.jewel(0, -6, 10, 8, 11)
    for t in (-1, 1):
        _lozenge(s, 30*t, -20, 4, 6, 10)


def _coin(s, x, y, z, r):
    _mint(s, ellipse(0, 0, r, r, 14), x, y, z, .53*r, GOLD)
    _lozenge(s, x, y, z+.55*r, .38*r, .53*r, STEEL)


def _value(s):
    _shank(s, -12, 7, 30, 32, 7, GOLD)
    _coin(s, -24, 33, 1, 16)
    # The merchant's tag hangs off one shoulder, with the price struck through.
    start = len(s.bm.verts)
    s.plate([(-21,15), (-8,29), (8,29), (21,15), (21,-28), (-21,-28)], SILVER, -3, 5, 2, GOLD)
    s.jewel(0, 19, 4, 6, 6, STEEL)
    s.tube([(0,19,8), (0,28,9), (-2,38,4), (-4,42,-3)], GOLD, 3, 7)
    _coin(s, 0, -6, 4, 15)
    s.tube([(-14,-21,13), (14,9,13)], GEM, 3.5, 7)
    _place(s, start, 27, 23, -15, 3)


def _protection(s):
    # Four cells of a ward, three silver, just one still carrying a live mark.
    _shank(s, 0, -2, 33, 33, 6, GOLD)
    for i in range(4):
        start = len(s.bm.verts)
        edge = [(0,50), (7,39), (14,31), (11,23), (0,16), (-11,23), (-14,31), (-7,39)]
        s.cut(edge, SILVER, -5, 3, (0,33,10))
        _lozenge(s, 0, 32, 9, 6, 11, GEM if i == 0 else STEEL)
        _place(s, start, i*90, y=-2)
    s.tube([(0,19,0), (9,5,2), (10,-5,3), (6,-12,3), (0,-15,3),
            (-6,-12,3), (-10,-5,3), (-9,5,2)], GOLD, 2.5, 6, True)
    s.jewel(0, -4, -2, 9, 11)
    _place(s, 0, 45)


def _swiftness(s):
    _shank(s, 13, -15, 30, 26, 7, flare=.35)
    for i in range(4):
        d = i*3-6
        blade(s, [(10,-5*i,d,5,4), (-10,13-10*i,d,10,7), (-31,24-13*i,d,8,5),
                  (-51+4*i,49-18*i,d,.6,1)], SILVER)
    s.tube([(-32,31,0), (-8,29,2), (12,21,3), (22,9,4), (23,-4,4)],
           GOLD, [1,5,7,8,2])
    s.jewel(8, 8, 4, 13, 13)
    _lozenge(s, 8, 8, 14, 5, 8, SILVER)
    _place(s, 0, -9)


def _luck(s):
    _shank(s, 0, -14, 32, 30, 7, GOLD)
    for i in range(4):
        start = len(s.bm.verts)
        _heart(s, 0, 17, 0, 16)
        _lozenge(s, 0, 13, 9, 2.6, 9, SILVER)
        _place(s, start, 90*i+12, y=17)
    s.jewel(0, 17, 6, 10, 10, SILVER)
    for t in (-1, 1):
        _lozenge(s, t*30, -21, 4, 5, 9, SILVER)
    _place(s, 0, 21)


def _tankiness(s):
    _shank(s, 0, -10, 34, 30, 11, STEEL, .2, 16)
    # Massive tread blocks wrap around the heart's armoured setting.
    for i in (-3,-2,-1,0,1,2,3):
        start = len(s.bm.verts)
        _mint(s, [(-11,-13), (11,-13), (8,12), (-8,12)], 0, -31, -8, 15)
        s.jewel(0, -32, 6, 4, 4, GOLD, 6)
        _place(s, start, i*36, y=-10)
    _mint(s, [(-36,10), (-22,26), (22,26), (36,10), (27,-10), (0,-27), (-27,-10)],
          0, 21, -7, 15, STEEL)
    _heart(s, 0, 23, 6, 21)


def _jump(s):
    # Two distinct thrusts, their tails narrowing to sparks between leaps.
    for y, scale, metal in [(-18,.81,GEM), (16,1,SILVER)]:
        for t in (-1, 1):
            blade(s, [(0,y+24*scale,0,10,7), (t*17*scale,y+9*scale,1,11,8),
                      (t*35*scale,y-5*scale,0,8,5), (t*48*scale,y-16*scale,0,.5,1)], metal)
        _lozenge(s, 0, y+21*scale, 6, 10*scale, 15*scale, GOLD)
        s.jewel(0, y+22*scale, 11, 5*scale, 7*scale, GEM if metal == SILVER else SILVER)
        for t in (-1, 1):
            s.tube([(t*x*scale,y+h*scale,d) for x,h,d in [(8,12,5), (19,2,6), (35,-8,3)]],
                   GOLD, [2.2,1.8,.5], 6)
    for x in (-17, 0, 17):
        _lozenge(s, x, -37+.62*abs(x), 1, 5, 13, SILVER if x else GEM)


def _slide(s):
    # A low, kicking sabaton with an iron sole and a spray of impact shards.
    s.plate([(-27,27), (-3,38), (8,5), (31,-8), (39,-22), (33,-30),
             (-19,-30), (-24,-19), (-18,-4)], STEEL, -9, 1, 2, GOLD)
    for i in range(3):
        _mint(s, [(-18,1), (12,12), (17,-3), (-11,-10)], -13+i*5, 25-i*12, -1, 10+i)
    _mint(s, [(-21,0), (-9,14), (12,5), (21,-9), (-18,-9)], 16, -16, 0, 11)
    s.jewel(-7, -9, 7, 9, 9)
    for i in range(3):
        s.jewel(-17+i*5, 26-i*12, 9+i, 3.2, 3.2, GOLD, 6)
    s.tube([(4,-21,10), (16,-18,11), (26,-19,10), (34,-23,6)], GOLD, [1,2,2,1], 6)
    s.tube([(-48,-32,0), (-10,-33,1), (31,-32,0), (45,-28,0)], GOLD, [1,4,4,1])
    for y in (-15, 1, 16):
        s.cut([(-53,y-3), (-24,y+4), (-19,y-4)], SILVER, -5, -1, (-30,y,4))
    for i in range(3):
        start = len(s.bm.verts)
        _lozenge(s, 0, 19, 0, 4, 13, SILVER if i == 1 else GEM)
        _place(s, start, 23-38*i, 37, -14)
    _place(s, 0, 9)


def _echo(s, count):
    # One, two or three comet dice. Matching pips repeat the count on each
    # exposed table, so the tier survives both foreshortening and overlap.
    layouts = {1: [(11,7,29,-23)], 2: [(-16,25,21,10), (20,-12,22,-18)],
               3: [(-30,8,16,17), (1,31,17,-8), (25,-7,19,-24)]}
    for i, (x,y,r,angle) in enumerate(layouts[count]):
        start = len(s.bm.verts)
        d = -9+i*3
        for t in (-1, 1):
            blade(s, [(t*r*.5,-r*.5,d,6,4), (t*r*.48-6,-r*1.35,d,6,4),
                      (t*r*.38-17,-r-24,d,3,3), (t*r*.31-27,-r-32,d,.5,.8)],
                  SILVER if t < 0 else GEM)
        _place(s, start, -10, x, y)
        start = len(s.bm.verts)
        p = r*.73
        edge = [(-p,-r), (p,-r), (r,-p), (r,p), (p,r), (-p,r), (-r,p), (-r,-p)]
        s.loft([[(k*a+u,k*b+v,h) for a,b in edge] for k,u,v,h in
                [(.86,-5,-7,-8), (1,-4,-5,-4), (1,0,0,4), (.86,0,0,7)]],
               SILVER, [GOLD, STEEL, GOLD])
        if count == 1:
            # Deep collet and four star studs on the large ace.
            s.ring(0, 0, 7, 16, 2.8, STEEL, 18)
            for a,b in ((-18,-18), (18,-18), (18,18), (-18,18)):
                s.jewel(a, b, 6, 4, 4, GOLD, 4)
        for j in range(count):
            a = (j-(count-1)*.5)*r*(.8 if count == 2 else .45)
            size = r*(.51 if count == 1 else .31 if count == 2 else .245)
            s.jewel(a, a, 6.9, size, size, GEM, 8)
        _place(s, start, angle, x, y, i*5-4)


def _card(s, x, y, angle):
    start = len(s.bm.verts)
    _mint(s, [(-22,-31), (22,-31), (22,31), (-22,31)], 0, 0, -8, 9, STEEL, .86)
    for i in range(4):
        a = radians(90*i)
        w,h = (6,22) if i%2 == 0 else (5,15)
        s.cut([(u*cos(a)-v*sin(a), u*sin(a)+v*cos(a)) for u,v in
               [(0,h), (w,7), (0,0), (-w,7)]], SILVER, 0, 2, (-8*sin(a),8*cos(a),7))
    s.jewel(0, 0, 4, 7, 10)
    _place(s, start, angle, x, y)


def _salvage(s):
    _card(s, 1, 17, -13)
    # The card springs free of a jagged break through the rim of a font.
    for t in (-1, 1):
        start = len(s.bm.verts)
        s.plate([(t*x,y) for x,y in [(4,-39), (16,-39), (34,-22), (40,-3),
                 (12,-3), (5,-16), (16,-19), (3,-28), (9,-31)]], SILVER, -7, 7, 1.6, GOLD)
        s.tube([(15*t,-5,7), (29*t,-5,9), (40*t,-4,6)], GOLD, 4)
        _lozenge(s, 26*t, -15, 8, 6, 9)
        _place(s, start, -t*10, z=3)
        _lozenge(s, 40*t, 19+6*t, 0, 6, 11, SILVER)
    _lozenge(s, -3, -39, 4, 7, 11, GOLD)


def _hunter(s):
    _card(s, 0, 14, 8)
    for t in (-1, 1):
        # Antlers frame the drop behind a hunter's trophy.
        blade(s, [(t*9,-21,1,5,4), (t*30,-11,1,9,6), (t*41,6,1,7,4),
                  (t*42,24,1,4,3), (t*36,39,1,.6,.8)], GOLD)
        blade(s, [(t*30,-9,3,5,4), (t*31,4,4,5,4), (t*26,21,4,.6,.8)], SILVER)
        blade(s, [(t*41,4,0,4,3), (t*50,15,0,3,2), (t*52,27,0,.6,.8)], SILVER)
    _skull(s, 0, -24, 3, 1.28)
    _lozenge(s, 0, -41, 14, 5, 10, SILVER)


def _ground(s):
    # Split strata and a life-font emerging like a new shoot.
    for t in (-1, 1):
        s.cut([(t*x,y) for x,y in [(3,-21), (22,-12), (50,-18), (32,-35), (10,-44)]],
              SILVER, -10, -3, (t*25,-25,8))
        blade(s, [(t*10,-20,1,4,3), (t*29,-9,2,8,5), (t*40,5,2,6,4), (t*47,17,2,.6,.8)], GOLD)
    _turned(s, 0, 1, [(-34,15,GOLD), (-28,18,SILVER), (-16,9,STEEL), (-12,10,GOLD),
                       (-9,18,SILVER), (5,29,GOLD), (10,30,STEEL), (12,24,STEEL)])
    s.tube([(a, 9, b) for a,b in ellipse(0, 1, 29, 14, 16)], GOLD, 2.4, 6, True)
    _heart(s, 0, -3, 11, 9)
    s.cut([(-14,27), (0,52), (14,27), (11,19), (0,14), (-11,19)], GEM, -4, 2, (0,26,13))
    for t in (-1, 1):
        _lozenge(s, t*27, 28, 0, 5, 9, SILVER)


def _ledger(s):
    _mint(s, [(-36,-45), (36,-45), (36,45), (-36,45)], 0, 0, -12, 7, STEEL)
    s.plate([(-33,-42), (34,-42), (34,42), (-33,42)], SILVER, -8, 0, 1.6)
    _mint(s, [(-34,-44), (36,-44), (36,44), (-34,44)], 0, 0, -1, 8, GEM, .9)
    s.tube([(-30,-43,2), (-30,43,2)], GOLD, 7, 10)
    for t in (-1,1):
        s.tube([(-30,t*28,3), (-30,t*34,3)], STEEL, 8)
        s.cut([(36,44*t), (36,23*t), (15,44*t)], GOLD, 3, 7, (30,38*t,11))
        # The same red account deals damage in both directions.
        s.plate([(-7,16*t), (6,35*t), (19,16*t), (11,16*t), (11,0), (1,0), (1,16*t)],
                SILVER, 6, 11, 1, GOLD)
    s.jewel(6, 0, 10, 13, 14, STEEL)
    _lozenge(s, 6, 0, 20, 6, 10)
    _place(s, 0, -14)


def _lining(s):
    # An open gorget, overlapping slabs and ballast hanging below the waist.
    s.plate([(-44,33), (-22,44), (-15,29), (0,21), (15,29), (22,44), (44,33),
             (33,11), (24,-37), (0,-48), (-24,-37), (-33,11)], STEEL, -11, 0, 2, GOLD)
    for t in (-1,1):
        s.tube([(0,19,1), (t*15,27,1), (t*23,42,1)], GOLD, 4)
        _mint(s, [(t*x,y) for x,y in [(-13,10), (9,4), (13,-13), (-9,-6)]], t*35, 32, -4, 12)
    for i in range(3):
        w = 27 + i*3
        _mint(s, [(-w,12), (0,4), (w,12), (w-4,-5), (0,-16), (4-w,-5)],
              0, -29+i*15, -3, 10+i*2)
        for t in (-1, 1):
            s.jewel(t*(w-8), -28+i*15, 6+i*2, 3.4, 3.4, GOLD, 6)
    _heart(s, 0, 8, 10, 16)


def _bell(s):
    s.ring(0, 37, -3, 11, 4, GOLD, 16)
    _turned(s, 0, -2, [(-32,36,GOLD), (-29,39,SILVER), (-25,38,GOLD), (-22,33,STEEL),
                        (-18,30,GOLD), (-14,28,SILVER), (8,25,SILVER), (19,21,GOLD),
                        (25,14,STEEL), (27,10,GOLD), (32,9,GOLD)], 18, .41)
    _heart(s, 0, 2, 8, 15)
    s.jewel(0, -35, -6, 12, 12, GOLD, 12)
    for t in (-1, 1):
        for i in range(2):
            r = 33+i*10
            s.tube([(t*(r+a),b,0) for a,b in [(0,-11), (3,0), (2,13), (-3,23)]],
                   GOLD if i else SILVER, [1,3.5,3,1])
    _place(s, 0, 14)


def _riot(s):
    # Raised, clenched gauntlet: four knuckles, curled fingers, thumb across.
    for t in (-1, 1):
        for i in range(2):
            start = len(s.bm.verts)
            _lozenge(s, 0, 41, -4, 6, 16, GEM if i else GOLD)
            _place(s, start, t*(49+25*i))
    _mint(s, [(-29,17), (23,15), (30,-6), (17,-26), (-19,-26), (-32,-8)], 0, -4, -8, 13, STEEL)
    for i,y in enumerate((22,29,27,20)):
        x = -24+15*i
        _mint(s, [(-8,9), (-4,14), (6,13), (8,7), (7,-11), (-6,-13)], x, y, -7, 16)
        _mint(s, [(-7,8), (7,7), (6,-8), (-6,-7)], x, y-17, 1, 11)
    s.plate([(16,-18), (32,-2), (31,13), (14,16), (-7,11), (-10,3), (3,-3)], SILVER, 5, 17, 2, GOLD)
    _mint(s, [(-26,10), (26,10), (29,-11), (-29,-11)], 0, -35, -6, 14)
    s.jewel(0, -34, 6, 14, 13)
    _place(s, 0, -9)


def _hammer(s):
    # A broad, ponderous head with an hourglass sunk into its cheek.
    s.tube([(0,-53,-4), (0,-45,-4), (0,26,-4)], STEEL, [9,8,6], 10)
    for y in range(-50, -8, 10):
        s.tube([(0,y,-4), (0,y+4,-4)], GOLD, 9)
    _mint(s, [(-40,-18), (40,-18), (40,18), (-40,18)], 0, 23, -11, 19, STEEL)
    for t in (-1, 1):
        _mint(s, [(t*x,y) for x,y in [(-10,16), (5,24), (12,21), (12,-21), (5,-24), (-10,-16)]],
              t*33, 23, -11, 23)
        s.cut([(-12,23+13*t), (12,23+13*t), (0,23)], GEM, 7, 10, (0,23+8*t,16))
        s.tube([(-15,23+15*t,9), (15,23+15*t,9)], GOLD, 3.4)
        s.tube([(15*t,9,9), (15*t,37,9)], GOLD, 2.3, 6)
        s.jewel(32*t, 23, 11, 7, 9, STEEL)
        _lozenge(s, 32*t, 23, 16, 4, 7, GOLD)
    s.jewel(0, -51, 0, 9, 9, SILVER)
    _place(s, 0, -32)


def _springs(s):
    # A real helical winding, with a snapped-off crystal turn at the top.
    for y in (-36, 34):
        _turned(s, 0, 0, [(y-7,25,GOLD), (y-4,31,SILVER), (y+4,31,GOLD), (y+7,25,STEEL)], 14, .38)
    path = [(24*cos(i*tau/18), -35+i*1.22, 9*sin(i*tau/18)) for i in range(58)]
    s.tube(path, GEM, 6.7, 8)
    s.tube([(x,y+4,z+2) for x,y,z in path], SILVER, 2.7, 6)
    for t in (-1, 1):
        _lozenge(s, t*39, t*17, 0, 6, 14)
        _lozenge(s, t*44, t*-3, 0, 4, 7, SILVER)
    _place(s, 0, -23)


def _tithe(s):
    # Slashed purse: the lowest coin has already fallen through the rent.
    _turned(s, -7, -3, [(-26,18,GOLD), (-22,29,SILVER), (-8,36,SILVER), (4,34,SILVER),
                         (21,18,STEEL), (25,14,GOLD), (30,17,SILVER), (41,26,GOLD), (45,23,STEEL)],
            14, .31)
    s.tube([(-25,26,1), (-19,24,6), (-6,24,8), (9,26,5), (23,34,1), (33,32,1), (41,22,1)],
           GOLD, [3,4,4,4,4,3,1])
    s.jewel(-6, 24, 7, 8, 8)
    s.plate([(-21,-22), (2,-4), (-6,-3), (20,12), (8,0), (15,-2), (-6,-22)], STEEL, 4, 12, 1, GEM)
    _coin(s, 12, -16, 10, 12)
    _coin(s, 35, -26, 0, 12)
    _coin(s, 5, -42, 0, 10)
    _place(s, 0, 10)


def _crown(s):
    # Leave daylight through the two halves of a broken heart. Sharp rays
    # alternate behind it, with the rear diadem visible across the opening.
    s.tube([(-35,-21,-4), (-19,-18,-8), (0,-17,-10), (19,-18,-8), (35,-21,-4)], GOLD, 5)
    for t in (-1, 1):
        s.cut([(t*x,y) for x,y in [(17,-29), (26,2), (49,26), (36,-29)]],
              SILVER, -7, 1, (t*33,-6,9))
        _lozenge(s, 45*t, 23, 4, 6, 10)
        blade(s, [(t*5,-24,4,6,4), (t*22,-5,5,7,5), (t*24,12,5,6,5),
                  (t*15,18,5,6,5), (t*4,10,6,1,2)], GOLD)
    for t in (-1, 1):
        blade(s, [(t*23,-19,-6,4,3), (t*29,2,-6,6,4), (t*23,22,-6,4,3),
                  (t*18,38,-6,.6,1)], SILVER)
        s.tube([(t*23,11,-5), (t*14,19,-3), (0,18,-2)], GOLD, [3,4,3], 6)
    _lozenge(s, 0, 32, -2, 10, 22, SILVER)
    _lozenge(s, 0, 34, 6, 5, 12)
    _mint(s, [(-38,13), (0,7), (38,13), (34,-6), (0,-13), (-34,-6)], 0, -32, -4, 16)
    for t in (-1, 1):
        s.jewel(t*24, -30, 10, 5, 6)
    _lozenge(s, 0, -34, 12, 9, 13)


def _lungs(s):
    s.tube([(0,48,0), (0,27,0), (0,10,0)], GOLD, 7, 10)
    for y in (45,35,25):
        s.tube([(0,y,0), (0,y+4,0)], SILVER, 8)
    for t in (-1, 1):
        shape = [(9,21), (15,31), (23,28), (34,10), (41,-14), (42,-34),
                 (36,-42), (14,-37), (6,-26), (8,-6)]
        _mint(s, [(t*(x-22), y+9) for x,y in shape], t*22, -9, -10, 19, GOLD)
        s.tube([(0,15,2), (t*8,7,8), (t*19,-4,10), (t*24,-18,10), (t*23,-32,8)],
               SILVER, [5,5,4,3,1])
        for i in (0,1):
            s.tube([(t*(16+i*7),-3-13*i,10), (t*(25+i*5),4-16*i,10),
                    (t*(27+i*8),10-20*i,8)], GEM, [3.5,3,1])
        _lozenge(s, t*18, -6, 13, 5, 9)
    s.jewel(0, 14, 6, 7, 8)


def _contract(s):
    # Black vellum, a death's head in sealing wax and a long white quill.
    s.plate([(-37,37), (24,37), (20,11), (19,-12), (25,-37), (-37,-37),
             (-42,-10), (-41,12)], STEEL, -8, 1, 2, GOLD)
    for t in (-1, 1):
        s.tube([(-44,37*t,0), (-37,37*t,0), (22,37*t,0), (30,37*t,0)], SILVER, [6,8,8,6], 10)
        for x in (-37,22):
            s.tube([(x-2,37*t,0), (x+2,37*t,0)], GOLD, 9)
    for y, end in [(22,9), (13,-2), (4,3)]:
        s.tube([(-30,y,2), (end,y,2)], GOLD, 2)
    s.jewel(-12, -19, 0, 20, 20, GEM, 12)
    _skull(s, -12, -18, 12, .68)
    blade(s, [(11,-21,5,1,2), (23,-1,7,7,5), (30,15,8,13,8), (44,31,8,8,5), (50,51,6,.6,1)], SILVER)
    _place(s, 0, -8)


RECIPES = {
    'coral_amulet': _coral, 'adrenaline_amulet': _adrenaline,
    'ring_of_defense': _defense, 'turbo_ring': _turbo, 'ring_of_fury': _fury,
    'ring_of_precision': _precision, 'fire_ring': _fire, 'ring_of_value': _value,
    'ring_of_protection': _protection, 'ring_of_swiftness': _swiftness,
    'ring_of_luck': _luck, 'ring_of_tankiness': _tankiness,
    'double_jump': _jump, 'damage_slide': _slide,
    'lucky_single': lambda s: _echo(s, 1), 'lucky_pair': lambda s: _echo(s, 2),
    'lucky_triple': lambda s: _echo(s, 3), 'salvagers_luck': _salvage,
    'hunters_luck': _hunter, 'rich_ground': _ground,
    'red_ledger': _ledger, 'lead_lining': _lining, 'banquet_bell': _bell,
    'riot_oath': _riot, 'slow_hammer': _hammer, 'glass_springs': _springs,
    'misers_tithe': _tithe, 'hollow_crown': _crown, 'copper_lungs': _lungs,
    'black_contract': _contract,
}

TINTS = {
    'coral_amulet': 'ff7864', 'adrenaline_amulet': 'ff3152',
    'ring_of_defense': '599cff', 'turbo_ring': '54f3da', 'ring_of_fury': 'ff4431',
    'ring_of_precision': 'e061ff', 'fire_ring': 'ff691f', 'ring_of_value': 'ffcf49',
    'ring_of_protection': '89ddff', 'ring_of_swiftness': '45edff',
    'ring_of_luck': '55e985', 'ring_of_tankiness': 'ff5b6a',
    'double_jump': '76ddff', 'damage_slide': 'ff8c39',
    'lucky_single': '79efae', 'lucky_pair': '42ebca', 'lucky_triple': '5baaff',
    'salvagers_luck': '4ce5b8', 'hunters_luck': 'ff924c', 'rich_ground': '7cf479',
    'red_ledger': 'eb2541', 'lead_lining': 'ff5365', 'banquet_bell': 'ff7469',
    'riot_oath': 'ff482a', 'slow_hammer': 'ffba48', 'glass_springs': '63deff',
    'misers_tithe': 'ff5733', 'hollow_crown': 'd256ff', 'copper_lungs': 'ff824c',
    'black_contract': 'cc304f',
}
