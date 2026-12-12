"""Original openwork castings for movement, fortune and costly bargains."""
from contextlib import contextmanager
from math import cos, radians, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse


@contextmanager
def _place(s, x=0, y=0, z=0, scale=1, angle=0, hand=1):
    """Pose one assembled ornament, including the setting and its stone."""
    start = len(s.bm.verts)
    yield
    c, t = cos(radians(angle))*scale, sin(radians(angle))*scale
    s.bm.verts.ensure_lookup_table()
    for i in range(start, len(s.bm.verts)):
        v = s.bm.verts[i]
        a, b, d = v.co
        v.co = x + c*a*hand - t*b, y + t*a*hand + c*b, z + scale*d


def _boss(s, outline, centre, z, rise, metal=SILVER, trim=GOLD):
    """Hammer a broad crown with a step between the rim and the field."""
    a, b = centre
    s.loft([[(a+(x-a)*k, b+(y-b)*k, z+rise*h) for x, y in outline]
            for k, h in ((.89,-.65), (1,-.35), (1,0), (.86,.36), (.61,.82), (.34,1))],
           metal, [STEEL, trim, trim, metal, metal])


def _wire(s, path, z, width, metal=GOLD):
    s.tube([(x,y,z) for x,y in path], metal, width, 6)


def _arc(s, x, y, z, w, h, start, end, width, metal, n=13):
    angles = [radians(start+(end-start)*i/(n-1)) for i in range(n)]
    _wire(s, [(x+w*cos(a), y+h*sin(a)) for a in angles], z,
          [width*(.1+.9*sin(tau*.5*i/(n-1))) for i in range(n)], metal)


def _foil(s, path, metal=SILVER, ridge=GOLD):
    """Swept, double ground leaf. Stations are x, y, depth, half-span."""
    rows = []
    for i, (x,y,z,w) in enumerate(path):
        a, b = path[max(0,i-1)], path[min(len(path)-1,i+1)]
        u, v = b[0]-a[0], b[1]-a[1]
        k = w/(u*u+v*v)**.5
        rows.append([(x-v*k*r, y+u*k*r, z+w*h) for r,h in
                     ((-1,0),(-.76,.31),(.08,.74),(.82,.26),(1,0),(.1,-.57))])
    s.loft(rows, metal)
    if ridge is not None:
        s.tube([p[2] for p in rows], ridge, [min(1.55, .19*p[3]) for p in path], 6)


def _kite(s, x, y, z, w, h, metal=SILVER):
    s.cut([(x,y+h),(x+w,y),(x,y-h),(x-w,y)], metal, z-3, z, (x,y,z+min(w,h)*.84))


def _spark(s, x, y, z, r, metal=SILVER):
    path = [(x+r*a,y+r*b) for a,b in
            ((0,1.28),(.26,.27),(1,0),(.26,-.27),(0,-1.28),(-.26,-.27),(-1,0),(-.26,.27))]
    s.cut(path, metal, z-3, z, (x,y,z+r*.6))


def _drop(s, x, y, z, r):
    _boss(s, [(x+r*a,y+r*b) for a,b in ((0,2.1),(.87,.34),(1,-.3),(.67,-.96),
                                         (0,-1.17),(-.67,-.96),(-1,-.3),(-.87,.34))],
          (x,y), z, r*.8, GEM)


def _heart(s, metal=GEM):
    half = [(0,12),(8,19),(17,20),(25,16),(29,8),(28,-1),(23,-9),(0,-30)]
    _boss(s, half+[(-x,y) for x,y in half[-2:0:-1]], (0,-4), 0, 10, metal)
    _wire(s, [(-23,4),(-20,10),(-15,13),(-10,13)], 6, [.5,2,2,.4], SILVER)


def _coin(s, x, y, z, r):
    s.loft([[(a,b,z+d*r) for a,b in ellipse(x,y,k*r,k*r,16)] for k,d in
            ((.92,-.34),(1,-.23),(1,.02),(.88,.15),(.74,.15),(.68,.05))],
           GOLD, [STEEL,GOLD,GOLD,SILVER,STEEL])
    _kite(s, x,y,z+.09*r, .38*r,.62*r, GOLD)


def _card(s, metal=STEEL):
    path = [(-21,-26),(-16,-31),(16,-31),(21,-26),(21,26),(16,31),(-16,31),(-21,26)]
    s.loft([[(x*k,y*k,d) for x,y in path] for k,d in
            ((.92,-5),(1,-3),(1,0),(.94,1.8),(.81,2),(.75,1))],
           metal, [SILVER,GOLD,SILVER,GOLD,STEEL])
    for y in (-20,20):
        _kite(s, 0,y,1.4, 9,3, SILVER)


def _skull(s):
    # A brow drawn down over two deep, dark sockets; individual gilt incisors.
    half = [(0,26),(11,24),(20,18),(25,9),(24,-3),(21,-7),(23,-13),(14,-17),(0,-19)]
    _boss(s, half+[(-x,y) for x,y in half[-2:0:-1]], (0,3), 0, 8)
    for side in (-1,1):
        with _place(s, hand=side):
            _boss(s, [(3,1),(18,8),(20,1),(18,-6),(10,-9),(5,-7)], (11,-1), 7, 2, STEEL, STEEL)
            s.jewel(12,-2,8.7, 3.7,4.7,GEM,6)
            _wire(s, [(1,1),(9,6),(16,9),(22,10)], 9, [1,2.6,2,.3])
            for x, y in ((3.2,-25),(9.8,-23)):
                _boss(s, [(x-3,-13),(x+3,-13),(x+2.5,y),(x-2,y)], (x,-18), 3, 4)
    s.cut([(0,-6),(-4,-14),(4,-14)], STEEL, 5,8, (0,-11,10), STEEL)


def _boot(s):
    sole = [(-29,-19),(-8,-19),(-2,-15),(15,-19),(34,-18),(39,-13),(38,-8),(-29,-10)]
    s.plate(sole, GOLD, -6,4,1.4)
    s.plate([(-28,-11),(-24,8),(-28,27),(0,25),(3,10),(14,3),(31,0),(38,-6),
             (37,-12),(14,-14),(-5,-10),(-11,-13)], STEEL, -7,3,2,SILVER)
    _boss(s, [(-29,12),(-24,29),(0,27),(6,9),(-8,1)], (-13,16), 3, 7)
    _boss(s, [(9,-10),(17,2),(30,1),(38,-5),(37,-11),(23,-13)], (25,-6), 3, 6)
    for x,y in ((0,6),(6,2)):
        _wire(s, [(x-3,y-9),(x+3,y+1)], 5, 2.1)
    s.jewel(-17,1,4, 8,9)


# Evasion, recovery and stride ------------------------------------------------

def featherstep(s):
    # Split vanes curl away from a quill just brushing the water.
    for side in (-1,1):
        with _place(s, -10,8,0, 1,-34,side):
            for i in range(4):
                y = -28+13*i
                _foil(s, [(0,y,i,2),(10,y+6,i,8),(19-i*2,y+17,i,6),(22-i*3,y+31,i,.6)],
                      GEM if i == 1 else SILVER)
    _foil(s, [(-31,-34,6,1),(-21,-10,7,4),(-7,14,8,4),(10,37,8,6),(28,55,5,.7)], GOLD)
    _arc(s,-24,-35,0, 30,8, 120,420, 3.2,SILVER,20)
    _arc(s,-24,-35,2, 17,4, 170,370, 2,GEM)
    _spark(s,28,-19,1,10)


def lightfoot(s):
    for x,y,side in ((-25,11,1),(18,-1,-1)):
        with _place(s,x,y,0, .94,-side*12,side):
            _boss(s, [(-8,-22),(-10,-6),(-18,8),(-14,19),(-4,23),(10,21),(16,14),
                      (13,4),(4,-7),(8,-21),(2,-26)], (-3,4), 0, 8)
            s.jewel(-2,-19,3, 10,11)
            for a,b,r in ((10,32,7),(-2,32,4.9),(-11,29,4),(-18,25,3.4),(-22,19,3)):
                s.jewel(a,b,0,r,r*1.3,SILVER,6)
    s.plate([(-46,-34),(19,-33),(13,-24),(48,-38),(12,-52),(19,-43),(-28,-42)],
            GOLD,-4,4,1.7,SILVER)
    _kite(s,-4,-38,4,15,4,GEM)


def spring_step(s):
    # Continuous helical spring, with the winding passing behind each turn.
    s.tube([(20*cos(a),-41+i*.88+4*sin(a),7*sin(a)) for i in range(49)
            for a in [i*tau/16]], GOLD,3.8,7)
    with _place(s, 4,19,2, 1.09,14):
        _boot(s)
    _arc(s,-6,-14,2, 38,29, 146,264, 4.4,SILVER)
    s.cut([(-47,-13),(-40,14),(-27,-9)],GEM,-4,3,(-39,-3,10))
    _kite(s,1,-46,0,31,5)


def quick_heel(s):
    with _place(s, 10,-3,0,1.2,-28):
        _boot(s)
    # A gold-edged lightning spur streaming out from the heel.
    s.plate([(-55,31),(-17,29),(-26,18),(1,15),(-44,-16),(-33,4),(-56,6),(-39,19)],
            GEM,3,10,1.8,GOLD)
    _foil(s,[(-52,-27,0,.6),(-32,-21,2,4),(-6,-9,3,.8)])
    _spark(s,28,28,0,10)


def skirmish_legs(s):
    # Articulated, fluted greaves caught mid-stride, one sabaton kicked back.
    for x,y,z,k,a in ((-19,2,-7,.91,-57),(14,-3,3,1.06,21)):
        with _place(s,x,y,z,k,a):
            _boss(s, [(-15,28),(14,23),(9,-2),(5,-24),(-8,-25),(-16,6)],(-3,5),0,8)
            _kite(s,-3,1,7,6,23,STEEL)
            _boss(s, [(-12,-17),(6,-20),(23,-30),(26,-36),(6,-38),(-15,-34)], (1,-29),1,7)
            _wire(s,[(-12,-30),(2,-34),(24,-34)],6,[2.8,2.3,1])
            s.jewel(1,25,5,16,16)
            _foil(s,[(-5,28,2,4),(-21,33,3,7),(-36,43,1,.6)])
            _wire(s,[(-10,6),(-3,1),(7,3)],9,[1.3,2.4,1.3])
            _wire(s,[(-9,-7),(-3,-11),(6,-8)],8,[1,2.2,1])


# Damage earned on the road -------------------------------------------------

def health_is_power(s):
    with _place(s,0,1,-6,1.68):
        _heart(s)
    # Twin pulse traces break out of the silver lightning in the centre.
    for side in (-1,1):
        with _place(s,hand=side):
            pulse = [(11,-1),(20,-1),(25,9),(31,-9),(35,0),(46,0)]
            _wire(s,pulse,9,[3,3.8,3.8,3.8,3.5,1],STEEL)
            _wire(s,pulse,11,[2,2.4,2.5,2.4,2,1],SILVER)
    bolt = [(5,49),(29,49),(8,12),(27,14),(-18,-50),(-9,-9),(-27,-12)]
    s.plate(bolt, GOLD,5,13,2,SILVER)
    s.cut([(7,45),(21,45),(0,7),(-19,-6)],SILVER,11,13.5, (0,18,17))
    s.cut([(-18,-5),(19,9),(-12,-34),(-3,-4)],SILVER,11,13.6, (3,2,16))


def money_is_power(s):
    # A sun-minted coin thrown upward by a rake of growing talons.
    _coin(s,-8,9,-5,36)
    _arc(s,-8,9,1,26,26,28,202,2.3,SILVER)
    _arc(s,-8,9,1,25,25,220,365,2.2,STEEL)
    for i in range(3):
        x = -45+18*i
        _foil(s,[(x,-49,5,.7),(x+9,-28,6,7),(x+29,-6,7,9),(x+44,13+6*i,5,6),
                 (x+53,27+9*i,3,.6)], GEM if i == 2 else SILVER)
    _spark(s,-31,33,5,10)


def checklist(s):
    with _place(s,0,0,0,1,-9):
        s.plate([(-32,39),(30,39),(27,-33),(-31,-38),(-27,0)],SILVER,-6,1,2,GOLD)
        for y,dx in ((37,2),(-37,-4)):
            _wire(s,[(-37+dx,y),(-30+dx,y),(24+dx,y),(35+dx,y)],2,[5,7,7,5],GOLD)
            s.jewel(35+dx,y,3,5,6,STEEL)
        for i in range(3):
            y = 19-19*i
            _wire(s,[(-3,y),(18,y)],2.3,2.4,STEEL)
            _wire(s,[(-24,y),(-18,y-6),(-7,y+8)],4,[2.5,4,1.6],GEM)
        with _place(s,20,-15,6,.89,12):
            _skull(s)


def gemstone(s):
    # An immense rose cut floating over the stratified underside of an island.
    for x,y,w,h in ((-25,-21,15,18),(24,-20,17,18),(-3,-26,21,25)):
        _kite(s,x,y,-4,w,h,STEEL)
    _foil(s,[(-49,-12,-2,.7),(-26,-17,0,6),(0,-21,1,8),(27,-16,0,6),(50,-10,0,.6)])
    outline = [(-42,14),(-25,36),(23,36),(42,14),(0,-26)]
    s.plate(outline,GOLD,-7,3,2)
    for panel,peak in [([(-37,14),(-23,33),(-12,14)],(-23,20,11)),
                       ([(37,14),(23,33),(12,14)],(23,20,11)),
                       ([(-22,33),(22,33),(11,14),(-11,14)],(0,25,15)),
                       ([(-37,12),(-13,12),(-2,-20)],(-18,6,11)),
                       ([(37,12),(13,12),(2,-20)],(18,6,11)),
                       ([(-11,12),(11,12),(0,-21)],(0,6,17))]:
        s.cut(panel,GEM,1,4,peak)
    _spark(s,19,35,10,12)
    _spark(s,-43,34,0,6)
    for side in (-1,1):
        with _place(s,hand=side):
            _foil(s,[(3,-30,2,.7),(21,-26,2,4),(39,-18,3,.6)])
            _wire(s,[(1,-23),(12,13),(24,34)],5,[.4,1.6,.4],SILVER)
    s.jewel(0,-35,2,5,10,GEM,6)


def collector(s):
    for i in (-1,1,0):
        with _place(s,i*24,7-abs(i)*8, -abs(i)*8,1.1,-31*i):
            _card(s, SILVER if i else STEEL)
            s.jewel(0,0,2,12,16,GEM if not i else GOLD,4)
    # The cards have been gathered under a single jewelled clasp.
    for side in (-1,1):
        with _place(s,hand=side):
            _foil(s,[(0,-30,5,4),(21,-28,6,9),(37,-16,6,7),(48,-2,5,.6)], GOLD,SILVER)
    s.jewel(0,-30,7,12,14)


def damage_aura(s):
    # A hooded silhouette within a persistent, outward-barbed orbit.
    _boss(s,[(-30,-24),(-17,-6),(-16,17),(-8,29),(0,32),(11,25),(17,14),(16,-7),
             (31,-24),(0,-35)],(0,0),-3,10)
    _boss(s,[(-13,5),(0,21),(13,5),(7,-9),(0,-15),(-7,-9)],(0,3),6,4,STEEL)
    for side in (-1,1):
        _wire(s,[(side*3,1),(side*10,5)],11,[2.6,1.4],GEM)
    for i in range(8):
        with _place(s, angle=i*45):
            _kite(s,0,38,-5,7,15,GEM if i%2 else GOLD)
    s.ring(0,0,-2,36,3.4,SILVER,28)
    _arc(s,0,-10,8,46,15,170,370,4,GEM,17)
    s.jewel(0,-24,10,7,10)


def shockwave(s):
    with _place(s,0,4,1,.79):
        _heart(s)
    for side in (-1,1):
        with _place(s,hand=side):
            for x,w,h,r,m in ((0,32,34,5,SILVER),(5,41,45,3.7,GOLD)):
                _arc(s,x,0,-2,w,h,-80,80,r,m)
            s.cut([(36,11),(54,0),(36,-11),(40,0)], GEM,-4,2,(44,0,9))
    s.plate([(-2,27),(7,12),(0,6),(5,-3),(-6,-23),(-2,-4),(-8,6),(0,13)], STEEL,5,10,.8)


def exploding_enemies(s):
    for i in range(11):
        with _place(s,angle=i*360/11):
            reach = (51,39,46)[i%3]
            s.cut([(-10,18),(5,reach),(7,reach-14),(13,26),(1,10)],
                  GOLD if i%2 else GEM,-10,-4,(1,25,5))
            if i%3 == 1:
                _kite(s,-3,48,0,4,7)
    with _place(s, 0,0,3,1.17,12):
        _skull(s)
        _wire(s,[(-6,25),(-1,18),(-6,14),(1,6)],8,[2,2.4,1.6,.3],STEEL)


def _sight(s, r):
    s.ring(0,0,2,r,5,SILVER,24)
    s.ring(0,0,4,r+4,2,GOLD,24)
    for i in range(4):
        with _place(s, angle=i*90):
            _kite(s,0,r,6,6,14,GOLD)


def crit_blast(s):
    for i in range(4):
        with _place(s,angle=45+i*90):
            _foil(s,[(-5,17,-8,3),(-3,37,-3,9),(4,58,1,.55)], GEM)
            _kite(s,11,45,0,3.8,7)
    _sight(s,24)
    _spark(s,0,0,5,16,GEM)
    s.jewel(0,0,11,6,6,SILVER)


def mega_crit(s):
    with _place(s,0,-10):
        _sight(s,28)
        s.jewel(0,0,1,17,19,GEM,4)
        _spark(s,0,0,13,7)
    s.plate([(-32,42),(-13,30),(0,51),(13,30),(32,42),(24,15),(0,10),(-24,15)],
            GOLD,2,11,2,SILVER)
    s.jewel(0,27,11,9,14,GEM,4)
    for side in (-1,1):
        _kite(s,side*45,-10,0,8,5,GEM)


# Coffers and the things that escape from them ------------------------------

def _chest(s, lid=True):
    # Bowed silver staves, dark joint and gilded corner irons. Origin at the lip.
    s.loft([[(x*w,y,d*h) for x,d in ((-1,-.7),(-.8,-1),(.8,-1),(1,-.7),
                                       (1,.7),(.8,1),(-.8,1),(-1,.7))]
            for y,w,h in ((-34,34,6),(-31,37,9),(-28,34,8),(-8,36,8),(-6,39,10),(-1,39,10),(1,34,7))],
           STEEL,[GOLD,GOLD,SILVER,STEEL,GOLD,SILVER])
    for side in (-1,1):
        x = side*26
        _wire(s,[(x,-30),(x+side,-6)],8,4,GOLD)
        s.jewel(x,-17,11,2.8,3,STEEL,6)
    if lid:
        _boss(s,[(-39,2),(-38,13),(-31,23),(-20,27),(20,27),(31,23),(38,13),(39,2)],
              (0,13),3,7)
        for side in (-1,1):
            _wire(s,[(side*28,2),(side*27,15),(side*23,24)],8,[4,4,3])
    _boss(s,[(-10,5),(10,5),(12,-9),(0,-21),(-12,-9)],(0,-6),10,6,STEEL)
    s.jewel(0,-7,15,7.5,10,GEM,6)


def big_chests(s):
    for i in (-1,1,0):
        with _place(s,23*i,17-11*abs(i),-3-abs(i)*3,.85,-36*i):
            _card(s,SILVER if i else STEEL)
            if i:
                _coin(s,0,0,2,13)
            else:
                _spark(s,0,0,3,15,GEM)
    with _place(s,0,-10,1,1.13):
        _chest(s,False)


def bonus_chest(s):
    # Buried Cache: the lid sits askew between dark, silver-edged scree.
    with _place(s,0,-1,-5,1,19):
        _chest(s)
    for x,y,w,h in ((-37,-14,16,13),(34,-11,20,15),(-19,-25,22,14),(14,-28,21,11),(0,-38,17,8)):
        s.cut([(x-w,y),(x-w*.45,y+h),(x+.35*w,y+.81*h),(x+w,y),(x+4,y-h)],
              STEEL,3,10,(x-4,y+4,17),SILVER)
        _wire(s,[(x-w,y),(x-w*.45,y+h),(x+.35*w,y+.81*h)],11,[.7,2.1,.6],SILVER)
    _spark(s,-25,33,2,11,GEM)
    _spark(s,-42,21,1,6)


def rare_treasure(s):
    with _place(s,-5,0,0,1.34,-17):
        _card(s)
        with _place(s,0,0,1,.62):
            _skull(s)
    _spark(s,28,24,4,19,GEM)
    _spark(s,38,0,2,8)
    _spark(s,-36,-30,4,11,GOLD)
    _drop(s,6,-38,8,7)


def level_up(s):
    with _place(s,-9,-11,-6,1.09,14):
        _card(s)
        s.jewel(-6,-5,2,8,12,GEM,4)
    # Rank stripes graduating into a free-standing ascending spearhead.
    for i in range(3):
        h = 32 if i == 2 else 18
        with _place(s,11,-30+23*i,4+i*2):
            s.plate([(-32,-7),(0,h),(32,-7),(0,3)],GEM if i == 2 else SILVER,-4,4,1.2,GOLD)
            _wire(s,[(-29,-5),(0,h-5),(29,-5)],5,[.6,3,.6])
    _spark(s,-32,29,0,10)


def bonus_chests(s):
    # A kill fills the coffer; show the trophy being paid in, not a card fan.
    with _place(s,-6,24,0,.93,-10):
        _skull(s)
    for x,y,r in ((-35,9,10),(23,23,8),(33,1,11),(-16,-4,10),(8,1,9)):
        _coin(s,x,y,6,r)
    with _place(s,0,-11,1,1.13):
        _chest(s,False)
    _spark(s,36,39,0,6)


def care_package(s):
    # Fluted canopy with a scalloped lower edge and taut suspension lines.
    for side in (-1,1):
        _wire(s,[(side*46,12),(side*20,-23)],-3,2.3)
        _wire(s,[(side*17,11),(side*12,-22)],-1,1.9,SILVER)
        with _place(s,hand=side):
            _boss(s,[(0,47),(19,44),(35,35),(44,23),(48,7),(34,13),(17,10)],(26,28),-3,10)
    _boss(s,[(0,49),(11,42),(18,27),(20,7),(0,14),(-20,7),(-18,27),(-11,42)],
          (0,30),2,10,GEM)
    with _place(s,0,-26,1,.71):
        _chest(s)


def faulty_chests(s):
    with _place(s,-9,3,-2,1,-12):
        _chest(s)
        s.plate([(14,26),(7,11),(15,7),(5,-9),(17,-5),(10,-32),(24,1),(18,3),(24,15),(16,14)],
                STEEL,7,13,.8,GEM)
    for x,y,a in ((27,-13,-33),(36,-26,-64)):
        with _place(s,x,y,12 if y < -20 else 5,.55,a):
            _card(s)
            _kite(s,0,0,2,11,16,GEM)
    for x,y,a in ((-26,38,33),(1,42,-8),(31,29,-38)):
        with _place(s,x,y,2,1,a):
            _kite(s,0,0,0,4,10,GOLD)


def conducting_bodies(s):
    # Retained for old inventories. A storm arcs from temple to temple.
    with _place(s,0,-2,-2,1.13):
        _skull(s)
    for side in (-1,1):
        with _place(s,angle=0 if side == 1 else 180):
            bolt = [(-7,50),(23,50),(5,29),(20,32),(-6,3),(-1,22),(-21,18)]
            s.plate(bolt,GEM,3,11,1.5,SILVER)
            s.plate([(53,28),(38,3),(49,6),(26,-29),(32,-6),(18,-12),(31,18)],
                    SILVER,-5,4,1.5,GOLD)
            _spark(s,36,8,6,9,GEM)


# Momentum ------------------------------------------------------------------

def rolling_start(s):
    # Fire tails pulled into the grooves of a turning hub.
    for y,w in ((25,7),(6,10),(-16,6)):
        _foil(s,[(-53,y+8,-4,.6),(-31,y,-3,w),(-8,y+1,0,w*.8),(10,y+10,2,.8)],GEM)
    with _place(s,13,0):
        s.ring(0,0,0,32,7,SILVER,26)
        s.ring(0,0,4,36,2.4,GOLD,26)
        for i in range(3):
            with _place(s,angle=i*120):
                _foil(s,[(0,2,1,4),(12,11,3,7),(13,24,3,6),(3,35,3,.6)],GOLD,SILVER)
        s.jewel(0,0,2,14,14)


def hunter_pace(s):
    with _place(s,3,1,0,1,-24):
        _boss(s,[(-29,-19),(-20,-4),(-10,8),(0,11),(11,7),(26,-9),(29,-18),
                 (24,-26),(16,-27),(0,-21),(-19,-27)], (0,-8),1,12)
        for x,y,a in ((-32,7,27),(-12,23,9),(10,24,-6),(31,8,-21)):
            with _place(s,x,y,0,1,a):
                s.jewel(0,0,0,10,14,GEM)
                _foil(s,[(-4,13,0,2.5),(-3,18,1,4),(0,26,0,.6)])
        for x in (-17,2,19):
            _foil(s,[(x,-21,-3,3),(x-6,-32,-3,4),(x-20,-50,-3,.6)],GOLD)


def low_slide(s):
    # Reclining runner, one elbow planted, leading boot pushing out of the skid.
    s.jewel(-26,24,2,12,14,SILVER)
    _wire(s,[(-34,26),(-16,22)],10,[3.7,2],STEEL)
    _foil(s,[(-25,16,1,7),(-16,6,1,13),(2,-11,0,10),(7,-12,1,4)],GEM)
    _wire(s,[(-23,9),(-33,-1),(-42,-17)],0,[6,5,3.5],SILVER)
    _wire(s,[(-16,8),(0,5),(10,14)],8,[6,5,3.7])
    _wire(s,[(0,-11),(18,1),(33,-15)],-3,[9,7,4.3],SILVER)
    _wire(s,[(-3,-10),(16,-15),(40,-17),(44,-6)],3,[9,7,6,4],SILVER)
    _foil(s,[(-53,-26,1,.5),(-21,-25,2,4),(29,-26,2,5),(54,-24,1,.6)])
    _foil(s,[(-49,-38,0,.5),(-18,-37,0,3),(19,-36,0,.6)],GEM)
    # Scarf, knee guard and grinding sparks keep the crouch legible against the skid.
    _foil(s,[(-18,11,7,2),(-35,13,6,5),(-51,8,4,.6)],GEM)
    s.jewel(18,-14,9,8,7,GOLD)
    s.jewel(-32,0,4,6,6,GOLD)
    _spark(s,37,-26,7,9)
    _spark(s,-32,-26,6,6)


def slipstream(s):
    # Two air currents part over and under a streamlined crystal.
    _foil(s,[(-52,4,2,.5),(-22,-1,2,8),(11,2,3,13),(48,3,0,.6)],GEM)
    _foil(s,[(-52,19,-2,.6),(-33,26,0,8),(-9,30,0,9),(15,27,1,6),(42,14,1,.7)])
    _foil(s,[(-37,-13,-3,.7),(-13,-24,0,6),(12,-28,0,9),(34,-22,1,7),(53,-7,1,.6)])
    _arc(s,-31,34,-1,13,11,5,275,3.8,GOLD)
    _arc(s,13,-35,-2,13,12,120,411,4,GOLD)
    _foil(s,[(-19,15,2,.6),(2,19,1,3),(29,16,2,.6)],GEM)
    _foil(s,[(-10,-11,2,.5),(12,-16,2,3),(37,-10,1,.6)],GEM)


def long_roll(s):
    # A tucked figure inside an incomplete forward arc with a long exit stroke.
    with _place(s,11,5):
        _arc(s,0,0,0,35,34,-62,238,5.8,SILVER,22)
        s.jewel(13,8,1,10,11)
        _foil(s,[(6,18,1,4),(-9,16,0,9),(-18,2,0,9),(-14,-11,1,5)])
        _wire(s,[(-13,-9),(4,-16),(14,-5)],1,[7,6,4],GOLD)
        _wire(s,[(-10,8),(2,-4),(12,-6)],5,[5,4,3],SILVER)
    s.plate([(-53,-29),(21,-28),(14,-20),(52,-32),(17,-47),(22,-38),(-40,-37)],
            GEM,-4,4,1.4,GOLD)
    _kite(s,-35,-13,1,15,4)
    _kite(s,-40,4,1,11,3)


def thoroughbred(s):
    # Racehorse in profile: ears pricked, dished bridge, streaming layered mane.
    for i in range(4):
        y = 27-14*i
        _foil(s,[(-1,y,0,4),(-16,y+6,0,9),(-36,y+2,-1,8),(-54+i*4,y+9,-2,.5)],
              GEM if i%2 else GOLD)
    _boss(s,[(-31,-40),(-26,-7),(-20,15),(-8,31),(12,28),(26,7),(14,-12),
             (7,-21),(4,-39),(-9,-48)],(-6,-7),1,9)
    _foil(s,[(-24,-33,8,.6),(-17,-9,8,6),(-8,13,7,3),(4,25,6,.6)],STEEL)
    for x in (-3,13):
        _foil(s,[(x,25,1,5),(x+1,36,1,6),(x+6,49,1,.5)])
    _boss(s,[(-5,26),(11,34),(24,27),(30,11),(47,-9),(44,-20),(35,-24),
             (27,-19),(24,-12),(6,-8),(-3,0)], (15,10),6,9)
    s.jewel(17,15,14,6,5)
    s.jewel(39,-10,11,4,3,STEEL,6)
    _wire(s,[(23,-14),(31,-4),(38,1)],13,[3.3,3,1.6])
    _wire(s,[(0,28),(5,12),(9,-5),(26,-10)],13,[2,3,2.4,1.7])
    s.jewel(7,0,15,5,6)


def ground_skimmer(s):
    # A swallow inches above the ground, forked tail and backswept primaries.
    _foil(s,[(10,-7,-5,5),(18,10,-4,8),(16,26,-5,6),(5,43,-6,.6)],GOLD)
    for y in (-4,-26):
        _foil(s,[(-51,y,0,.65),(-30,-12,1,4),(-5,-11,2,6),(7,-10,2,.6)])
    _foil(s,[(-26,-14,2,.5),(1,-12,3,9),(25,-6,4,11),(38,-6,4,6),(53,-9,2,.7)],GEM)
    for i in range(3):
        _foil(s,[(16-9*i,-6,5,4),(2-9*i,14-6*i,6,10),(-21-6*i,31-9*i,5,7),
                 (-47,43-13*i,3,.6)])
    s.jewel(30,-4,11,3.6,4,STEEL)
    _foil(s,[(-44,-35,0,.6),(-14,-33,1,4),(19,-34,1,5),(50,-31,1,.6)])
    _spark(s,20,-26,2,9,GOLD)


# Greed: every gift carries a price -----------------------------------------

def glass_cannon(s):
    # Brittle crystal bombard. A fracture runs straight across the bright barrel.
    with _place(s,-4,4,0,1,28):
        s.loft([[(x,y,z) for y,z in ellipse(0,0,r,r*.72,10)] for x,r in
                ((-41,7),(-35,16),(-25,20),(-18,20),(20,14),(26,18),(35,18),(38,15))],
               STEEL,[GOLD,GEM,SILVER,GEM,GOLD,SILVER,GOLD])
        _wire(s,[(-13,16),(-3,6),(-9,1),(6,-11)],12,[1,2.3,2,1],STEEL)
        _wire(s,[(37,-14),(40,-7),(41,4),(39,14)],4,[2,4,4,2],STEEL)
        for x,y,a in ((49,15,-34),(55,-1,-91),(46,-14,34)):
            with _place(s,x,y,1,1,a):
                _kite(s,0,0,0,4,9,GEM)
    s.ring(-16,-22,8,19,5.2,SILVER,18)
    s.ring(-16,-22,11,22,2,GOLD,18)
    for i in range(3):
        a = i*tau/6
        _wire(s,[(-16+t*cos(a),-22+t*sin(a)) for t in (-18,18)],9,3)
    s.jewel(-16,-22,11,9,9)
    _spark(s,-33,13,7,10)


def rising_star(s):
    # A comet with a minted star for a head, shedding gold on the way up.
    for x,y in ((-48,-12),(-40,-42),(-14,-52)):
        _foil(s,[(x,y,-3,.6),(x*.58,y*.53,-3,6),(4,9,-5,9)],SILVER)
    with _place(s,10,13,1,1,-12):
        star = [(r*sin(i*tau/10),r*cos(i*tau/10)) for i in range(10)
                for r in [17 if i%2 else 41]]
        s.cut(star,GOLD,-8,1,(0,0,16),SILVER)
        s.jewel(0,0,11,13,14,GEM,5)
    _coin(s,19,-32,2,13)
    _coin(s,-35,22,1,11)


def juggernaut(s):
    # Massive riveted sallet, heart-shaped gorget and heavy pauldrons.
    for side in (-1,1):
        with _place(s,hand=side):
            _boss(s,[(14,-9),(30,-4),(44,-11),(52,-31),(34,-39),(9,-27)],(30,-20),-4,10)
            _foil(s,[(19,8,-4,7),(34,22,-3,8),(40,43,-3,.6)],GOLD)
    half = [(0,41),(15,37),(25,25),(28,3),(21,-16),(0,-29)]
    _boss(s,half+[(-x,y) for x,y in half[-2:0:-1]],(0,9),0,10,STEEL)
    for side in (-1,1):
        with _place(s,hand=side):
            _boss(s,[(2,7),(24,17),(23,28),(11,40),(0,42)],(11,26),6,8)
            _wire(s,[(4,1),(22,9)],10,[3,1.6],GEM)
            _boss(s,[(7,-6),(27,1),(24,-17),(4,-30)],(15,-14),7,7)
            s.jewel(37,-22,5,5,6,STEEL)
    _kite(s,0,15,10,7,32,GOLD)
    with _place(s,0,-27,11,.72):
        _heart(s)


def up_the_ante(s):
    # Loaded die ascending through a pair of grasping barbs.
    with _place(s,-5,-3,1,1,-15):
        s.plate([(-28,21),(10,33),(32,16),(32,-20),(-8,-33),(-31,-14)],
                SILVER,-8,4,3,GOLD)
        s.plate([(-6,2),(30,14),(30,-18),(-6,-30)],STEEL,3,7,1.5,GOLD)
        _wire(s,[(-28,20),(-7,3),(-7,-30)],6,2)
        for x,y in ((-17,1),(4,0),(20,4),(4,-18),(20,-13),(12,-7),(3,18)):
            s.jewel(x,y,7 if y < 7 else 4,5 if x < 0 else 4,5,GEM,6)
    for side in (-1,1):
        with _place(s,hand=side):
            _foil(s,[(4,-41,-3,1),(29,-35,-3,6),(41,-11,-3,6),(41,17,-4,3)])
            s.cut([(31,7),(35,39),(50,10),(41,14)],GEM,-8,0,(39,19,7))
    _kite(s,0,40,1,9,12,GOLD)


def double_trouble(s):
    # Two beneficiaries of one pact. The smaller heart has horns and eyes.
    with _place(s,-18,-10,3,1.23,21):
        _heart(s)
        _wire(s,[(-11,-3),(11,-3)],13,3.8,SILVER)
        _wire(s,[(0,8),(0,-14)],13,3.8,SILVER)
    _arc(s,-6,1,-3,38,35,59,150,3.5,GOLD)
    _arc(s,4,-2,-3,38,35,238,337,3.5,GOLD)
    with _place(s,21,9,-6,1.06,-15):
        for side in (-1,1):
            _foil(s,[(side*16,10,-3,4),(side*22,24,-3,6),(side*23,39,-3,.6)],GOLD)
        _heart(s,STEEL)
        for side in (-1,1):
            _wire(s,[(side*4,-2),(side*18,5)],10,[4,1.5],GEM)


def bribe(s):
    # A gauntleted palm handing over a heart-stamped florin.
    _coin(s,4,17,-4,30)
    with _place(s,4,19,3,.71,-8):
        _heart(s)
    _foil(s,[(-35,-19,-2,4),(-20,-21,-1,14),(-3,-25,-1,11),(17,-23,0,7),
             (39,-12,1,6),(53,-12,2,.7)])
    _wire(s,[(-31,-17),(-16,-11),(-7,-13),(6,-17)],8,[6,8,6,3.5],SILVER)
    _wire(s,[(-11,-30),(9,-32),(31,-22),(46,-13)],1,[4,4,3,1.1])
    _boss(s,[(-51,-7),(-34,-5),(-22,-31),(-37,-44),(-50,-32)],(-38,-22),3,8,STEEL)
    s.jewel(-37,-23,11,7,8)
    _spark(s,-34,23,1,10)


def damage_seeker(s):
    # A sight set into the iris; the price is already falling from the lower lid.
    eye = [(-51,7),(-34,26),(-15,34),(5,36),(30,28),(51,7),(28,-10),
           (10,-17),(-12,-17),(-32,-8)]
    _boss(s,eye,(0,8),-5,9,STEEL)
    for side in (-1,1):
        with _place(s,hand=side):
            _foil(s,[(0,31,4,4),(20,30,4,7),(38,18,4,5),(52,8,3,.6)])
            _foil(s,[(2,-16,4,3),(22,-12,5,5),(48,5,3,.6)])
    with _place(s,0,8,4,.75):
        _sight(s,22)
        s.jewel(0,0,2,16,17)
        _kite(s,0,0,14,5,15,STEEL)
    _drop(s,-16,-33,3,10)
    _drop(s,13,-26,1,6)


def brute_force(s):
    # A clenched, mail-clad fist with the thumb crossing the curled fingers.
    with _place(s,0,0,0,1,-13):
        _boss(s,[(-31,18),(23,17),(30,-8),(17,-33),(-18,-35),(-32,-7)],(0,-6),-4,9,STEEL)
        for i in range(4):
            x = 15*i-25
            y = (31,40,38,29)[i]
            _boss(s,[(x-8,y-6),(x-3,y),(x+5,y-1),(x+8,y-7),(x+7,1),(x-6,-2)],
                  (x,15),3,10)
            _wire(s,[(x-6,10),(x+6,8)],12,[1.6,2.4])
        _wire(s,[(29,-11),(34,6),(21,16),(1,14)],12,[8,10,9,6],SILVER)
        _boss(s,[(-25,-23),(21,-19),(25,-42),(-24,-45)],(0,-31),2,7)
        s.jewel(0,-31,9,14,12,GEM,4)
        for x in (-17,17):
            s.jewel(x,-31,8,4,5,STEEL,6)
        _wire(s,[(25,-7),(32,4),(24,11)],20,[1.5,3,1.5])
    for side in (-1,1):
        with _place(s,hand=side):
            s.cut([(31,32),(52,39),(38,22),(50,19),(31,10)],GEM,-7,-1,(37,26,6))
            _kite(s,43,-10,0,5,10)


def slippery_slope(s):
    _foil(s,[(-52,14,1,1),(-34,5,0,8),(1,-10,0,6),(39,-25,0,7),(53,-28,0,.6)])
    for x,y,h in ((-36,7,29),(-18,-2,42),(-3,-8,23),(32,-22,24)):
        s.cut([(x-8,y),(x+8,y-5),(x+2,y-h)],GEM,-6,1,(x,y-9,8))
    _coin(s,-22,27,0,17)
    _coin(s,20,12,1,22)
    _foil(s,[(-6,43,0,.7),(10,37,0,3),(29,40,0,.6)],GOLD)
    _drop(s,14,-34,0,9)


def hoarder(s):
    # A bulging purse cinched shut over its single remaining offer.
    with _place(s,2,21,-7,.93,11):
        _card(s)
        s.jewel(0,10,2,10,13)
    for side in (-1,1):
        with _place(s,hand=side):
            _foil(s,[(9,11,-4,3),(22,29,-3,9),(41,37,-4,.7)])
    _boss(s,[(-18,15),(17,16),(37,-4),(42,-22),(34,-38),(11,-45),(-18,-44),
             (-36,-36),(-43,-22),(-35,-3)], (0,-18),-3,12,STEEL)
    for side in (-1,1):
        with _place(s, hand=side):
            _foil(s,[(17,10,2,.7),(29,-11,2,8),(30,-26,1,6),(17,-41,0,.7)])
    _wire(s,[(-22,11),(2,9),(21,14)],6,5,GOLD)
    _coin(s,0,-17,8,21)
    _wire(s,[(-7,-16),(-7,-10),(0,-6),(7,-10),(7,-16)],15,2.5,STEEL)
    s.jewel(0,-22,13,11,10,GEM,6)


def bloodthirst(s):
    # A dark open maw; paired silver fangs frame the siphoned drop.
    _boss(s,[(-42,13),(-26,28),(0,23),(26,28),(42,13),(29,-14),(0,-32),(-29,-14)],
          (0,4),-6,6,STEEL)
    for side in (-1,1):
        with _place(s,hand=side):
            _foil(s,[(0,26,3,6),(17,33,3,10),(39,23,2,8),(51,12,1,.6)],GEM)
            _foil(s,[(0,-31,-1,3),(21,-24,0,6),(42,2,0,.7)],GEM)
            _foil(s,[(26,22,4,9),(26,10,5,12),(23,-6,7,7),(17,-21,7,.55)])
            s.cut([(1,24),(15,24),(10,5)],SILVER,1,5,(8,17,12))
    _drop(s,0,-24,5,13)
    _drop(s,27,-35,1,6)


def cursed_arsenal(s):
    for side in (-1,1):
        with _place(s,0,0,side*3,1,side*45):
            _wire(s,[(0,-57),(0,-25)],0,5,STEEL)
            s.jewel(0,-57,2,7,8)
            for y in (-50,-43,-36):
                _wire(s,[(-5,y-2),(5,y+2)],4,1.8)
            s.cut([(-8,-27),(-11,36),(0,64),(11,36),(8,-27)],SILVER,-6,0,(0,31,10))
            _kite(s,0,12,7,4,28,GEM)
            for hand in (-1,1):
                _foil(s,[(0,-29,3,5),(hand*14,-28,4,6),(hand*24,-18,4,.7)],GOLD)
            s.jewel(0,-29,8,7,8)
    # The curse is watching between the blades.
    _boss(s,[(-29,4),(0,17),(29,4),(0,-17)],(0,2),7,7,STEEL)
    s.jewel(0,2,12,14,12)
    _kite(s,0,2,21,4,11,STEEL)
    for side in (-1,1):
        _foil(s,[(side*8,11,9,4),(side*14,22,8,6),(side*9,40,7,.6)],GEM)


RECIPES = {
    "featherstep": featherstep,
    "lightfoot": lightfoot,
    "spring_step": spring_step,
    "quick_heel": quick_heel,
    "skirmish_legs": skirmish_legs,
    "health_is_power": health_is_power,
    "money_is_power": money_is_power,
    "checklist": checklist,
    "gemstone": gemstone,
    "collector": collector,
    "damage_aura": damage_aura,
    "shockwave": shockwave,
    "exploding_enemies": exploding_enemies,
    "big_chests": big_chests,
    "crit_blast": crit_blast,
    "mega_crit": mega_crit,
    "bonus_chest": bonus_chest,
    "rolling_start": rolling_start,
    "hunter_pace": hunter_pace,
    "low_slide": low_slide,
    "slipstream": slipstream,
    "rare_treasure": rare_treasure,
    "level_up": level_up,
    "bonus_chests": bonus_chests,
    "care_package": care_package,
    "faulty_chests": faulty_chests,
    "conducting_bodies": conducting_bodies,
    "long_roll": long_roll,
    "thoroughbred": thoroughbred,
    "ground_skimmer": ground_skimmer,
    "glass_cannon": glass_cannon,
    "rising_star": rising_star,
    "juggernaut": juggernaut,
    "up_the_ante": up_the_ante,
    "double_trouble": double_trouble,
    "bribe": bribe,
    "damage_seeker": damage_seeker,
    "brute_force": brute_force,
    "slippery_slope": slippery_slope,
    "hoarder": hoarder,
    "bloodthirst": bloodthirst,
    "cursed_arsenal": cursed_arsenal,
}

TINTS = {
    "featherstep": "91edff",
    "lightfoot": "80facc",
    "spring_step": "9cf562",
    "quick_heel": "ff8325",
    "skirmish_legs": "3ae1cc",
    "health_is_power": "fa3553",
    "money_is_power": "ff9829",
    "checklist": "ed4d42",
    "gemstone": "37deff",
    "collector": "b876ff",
    "damage_aura": "eb446e",
    "shockwave": "fc3662",
    "exploding_enemies": "ff5229",
    "big_chests": "68f7c0",
    "crit_blast": "ff6728",
    "mega_crit": "ff294f",
    "bonus_chest": "f0a037",
    "rolling_start": "ff591d",
    "hunter_pace": "85e96a",
    "low_slide": "6decbe",
    "slipstream": "58d8ff",
    "rare_treasure": "db76ff",
    "level_up": "9efa58",
    "bonus_chests": "fc9732",
    "care_package": "5cdaff",
    "faulty_chests": "ff5330",
    "conducting_bodies": "4fb4ff",
    "long_roll": "5ff6ce",
    "thoroughbred": "ff7937",
    "ground_skimmer": "45d7ff",
    "glass_cannon": "73edff",
    "rising_star": "ff7143",
    "juggernaut": "ff3549",
    "up_the_ante": "ff3e46",
    "double_trouble": "f33e58",
    "bribe": "ff5062",
    "damage_seeker": "ef2046",
    "brute_force": "fd5329",
    "slippery_slope": "45d7ff",
    "hoarder": "72e852",
    "bloodthirst": "f01537",
    "cursed_arsenal": "b748ff",
}
