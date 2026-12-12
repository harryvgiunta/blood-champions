"""Mastery castings for the upgrade badges, including retired inventory entries."""
from math import atan2, cos, degrees, hypot, pi, radians, sin, tau

from portal_metalwork import GEM, GOLD, SILVER, STEEL, ellipse
from portal_relics import _pose
from portal_rewards import blade


def _flare(s, x, y, d, r, metal=SILVER):
    # Concave four-ray burst; the silver facets run all the way to the bezel.
    points = []
    for i in range(8):
        a = i*pi/4
        length = r * (.39 if i % 2 else 1)
        points.append((x + length*cos(a), y + length*sin(a)))
    s.cut(points, metal, d-5, d, (x, y, d+8))
    s.jewel(x, y, d+4, .34*r, .34*r, GEM, 6)


def _sweep(s, x, y, d, r, start, end, width, metal=SILVER):
    """A gilded crescent, fine at the tail, with mass towards the strike."""
    path = []
    for i in range(13):
        t = i/12
        a = radians(start + t*(end-start))
        w = .6 + width*sin(pi*t)**.8*(.47+.95*t)
        path.append((x+r*cos(a), y+r*sin(a), d+3*t, w, 1+.58*w))
    blade(s, path, metal)


def _drop(s, x, y, z, r):
    outline = [(0,2), (.43,1.02), (.88,.29), (1,-.23), (.89,-.71), (.52,-1.1),
               (0,-1.24), (-.52,-1.1), (-.89,-.71), (-1,-.23), (-.88,.29), (-.43,1.02)]
    s.loft([[(x+r*k*u, y+r*(k*v-.22*(1-k)), z+d) for u,v in outline]
            for k,d in [(.83,-6), (1,-2), (.97,1), (.84,3), (.55,7), (.24,8)]],
           GEM, [STEEL, SILVER, GOLD, GEM, GEM])
    s.tube([(x+u*r, y+v*r, z+d) for u,v,d in [(-.58,.24,5), (-.68,-.2,5.5), (-.54,-.57,5)]],
           SILVER, [.04*r, .105*r, .025*r], 6)


def _arrow(s, tail, tip, d, k=1, flights=True, metal=SILVER):
    """A long fluted lozenge with split barbs, ferrule and two vanes."""
    start = len(s.bm.verts)
    x, y = tail
    dx, dy = tip[0]-x, tip[1]-y
    h = hypot(dx,dy)
    s.tube([(0,t,0) for t in (0, 4*k, h-23*k, h-15*k)], GOLD, [3*k, 4*k, 3.4*k, 4*k])
    if flights:
        s.tube([(0,6*k,3*k),(0,h-24*k,3*k)], SILVER, 1.7*k, 6)
        s.tube([(0,24*k,0),(0,27*k,0),(0,30*k,0)], STEEL, [4*k,5*k,4*k])
        for side in (-1, 1):
            s.cut([(side*u*k,v*k) for u,v in [(1,4),(12,0),(12,17),(1,29)]],
                  metal, -4*k, k, (side*6*k, 13*k, 5*k))
            s.tube([(side*11*k, 8*k, 2*k), (side*3*k, 15*k, 4*k)], GEM, 1.6*k, 6)
    s.tube([(0,h-24*k,0),(0,h-20*k,0),(0,h-15*k,0)], STEEL, [4*k, 6*k, 5*k])
    s.cut([(u*k,h+v*k) for u,v in [(0,0),(16,-31),(0,-23),(-16,-31)]],
          metal, -5*k, k, (0,h-16*k,9*k))
    s.jewel(0,h-18*k,6*k,5*k,7*k,GEM,4)
    _pose(s, start, degrees(atan2(-dx,dy)), x, y, d)


def _hilt(s, y, d):
    s.tube([(0, y-28, d), (0,y,d)], STEEL, 5)
    for j in range(3):
        v = y-22+6*j
        s.tube([(-5,v-2,d+2),(0,v,d+5),(5,v+2,d+2)], GOLD, 1.6, 6)
    s.jewel(0, y-28, d-4, 7, 7, SILVER)
    s.cut([(-24,y+9), (-20,y-3), (0,y-8), (20,y-3), (24,y+9), (0,y+3)],
          GOLD, d-6, d+3, (0,y,d+10), STEEL)
    s.jewel(0,y,d+6,8,9,GEM,6)


def _sword(s, angle, x=0, y=0, d=0, serrated=False):
    start = len(s.bm.verts)
    _hilt(s,-21,0)
    s.cut([(-10,-20),(-13,-7),(-9,33),(0,56),(9,33),(13,-7),(10,-20)],
          SILVER, -6, 0, (0,1,9), STEEL)
    s.tube([(0,-13,8),(0,3,9),(0,43,2.2)], GOLD,[2,2.1,.35],6)
    if serrated:
        for j in range(4):
            v = -14+13*j
            s.cut([(7,v),(24-j,v-6),(9,v+13),(6,v+8)], SILVER, -5, 1, (11,v+4,5))
    _pose(s,start,angle,x,y,d)


def _shield(s, x, y, d, w, h):
    outline = [(0,1),(.56,.78),(1,.73),(.93,.04),(.76,-.39),(.42,-.77),(0,-1.06),
               (-.42,-.77),(-.76,-.39),(-.93,.04),(-1,.73),(-.56,.78)]
    s.loft([[(x+w*u*k, y+h*v*k, d+z) for u,v in outline]
            for k,z in [(.9,-7),(1,-4),(1,1),(.91,4),(.76,5),(.71,3),(.41,6),(.15,7)]],
           STEEL, [GOLD, STEEL, GOLD, SILVER, GOLD, STEEL, STEEL])
    for side in (-1,1):
        s.jewel(x+side*.81*w,y+.58*h,d+3,.093*w,.093*w,GOLD,6)


# Open-skill and melee masteries.
def echo_cast(s):
    # A second full flash travelling along the wake of the first.
    _sweep(s,-19,13,-6,40,176,303,5)
    _sweep(s,14,-12,-5,39,-12,113,6)
    _flare(s,-23,-17,0,28)
    _flare(s,20,14,3,36)
    for x,y in [(-33,16),(29,-28)]:
        s.jewel(x,y,-2,5,8,GEM,4)


def focused_force(s):
    # Four heavy compression jaws close on a single point.
    for i in range(4):
        start = len(s.bm.verts)
        s.cut([(0,13),(-22,39),(-12,48),(0,39),(12,48),(22,39)],
              SILVER, -7, 1, (0,29,11))
        s.tube([(-12,39,6),(0,27,11),(12,39,6)], GOLD, [1,2.6,1], 6)
        _pose(s,start,90*i)
    s.ring(0,0,-2,16,4,STEEL,20)
    s.jewel(0,0,0,16,16,GEM,4)


def broad_arc(s):
    # Cleave sector spanning three targets. The pivot is a separate casting.
    for a in (-56,0,56):
        start = len(s.bm.verts)
        s.cut([(-4,-35),(-11,7),(0,21),(11,7),(4,-35)],STEEL,-8,-4,(0,0,1))
        s.jewel(0,17,-1,8,10,GEM,6)
        _pose(s,start,a,y=-33+33*cos(radians(a)),x=-33*sin(radians(a)))
    _sweep(s,0,-33,1,57,161,19,10)
    _sweep(s,0,-33,-6,74,135,45,3,GOLD)
    s.jewel(0,-33,-7,13,13,SILVER)
    s.jewel(0,-33,1,7,7)


def bloodletting(s):
    # A single garnet drop above a spreading ripple.
    _drop(s,0,0,0,25)
    for rx,ry,z,metal in [(30,9,-4,GOLD),(46,15,-9,SILVER)]:
        s.tube([(x,y-32,z) for x,y in ellipse(0,0,rx,ry,26)],metal,3.1,loop=True)
    for side in (-1,1):
        s.jewel(35*side,-8,-3,5,8,GEM,6)


def serrated_edge(s):
    _sword(s,-34,-6,2,serrated=True)
    _drop(s,31,-26,2,11)
    s.jewel(42,1,0,4,7,GEM,4)


def opening_vein(s):
    # An inverted stiletto between torn, branching channels.
    for side in (-1,1):
        s.tube([(side*x,y,-4) for x,y in [(42,26),(27,12),(30,-2),(13,-14),(12,-33)]],
               GEM,[1,5,5.5,4,1])
        s.tube([(side*30,-2,-5),(side*43,-6,-4),(side*49,-16,-3)],GOLD,[4,3.5,.5])
    start = len(s.bm.verts)
    _hilt(s,-13,0)
    s.cut([(-12,-12),(-13,1),(0,26),(13,1),(12,-12)], SILVER,-6,0,(0,1,9))
    _pose(s,start,180,y=5)
    _drop(s,0,-38,2,10)


def arcane_focus(s):
    # A suspended lens gripped by the tines of a crozier.
    s.ring(0,13,-6,31,2.6,GOLD,28)
    for k in (-1,1):
        blade(s,[(0,-29,-2,6,4),(k*25,-17,0,9,6),(k*36,3,2,7,5),
                 (k*34,17,3,4,3),(k*28,27,3,.6,1)],SILVER)
    s.tube([(0,-51,0),(0,-29,0),(0,-22,0)],STEEL,[6,8,12])
    s.jewel(0,-28,3,10,8,SILVER)
    s.jewel(0,15,-4,19,35,GEM,4)
    s.cut([(-6,15),(0,38),(6,15),(0,4)],SILVER,5,9,(0,18,14))


def spell_cast(s):
    # A spell-hourglass with a falling spark, not a faster projectile.
    for side in (-1,1):
        s.tube([(x,side*y,-3) for x,y in [(-29,44),(-19,41),(19,41),(29,44)]],
               GOLD,[4,6,6,4])
        s.loft([[(x,side*y,d) for x,d in ellipse(0,0,r,r*.48,12)]
                for y,r in [(0,5),(15,19),(30,24),(37,23)]], GEM,[GOLD,SILVER,STEEL])
        # Glass window onto the two halves of the sand chamber.
        s.cut([(-17,side*32),(17,side*32),(0,side*9)],GEM,2,10,(0,side*24,15))
        _sweep(s,0,0,-4,39,90*side,90*side+124,5)
    _flare(s,0,0,7,17)


def guardians_instinct(s):
    _shield(s,0,0,-5,43,48)
    eye = [(-37,3),(-20,17),(0,22),(20,17),(37,3),(20,-11),(0,-16),(-20,-11)]
    s.cut(eye,SILVER,0,5,(0,3,12))
    s.ring(0,3,11,13,3,STEEL,22)
    s.jewel(0,3,10,11,13)
    s.jewel(0,3,17,3,10,STEEL,4)
    s.jewel(0,-28,1,5,9,GOLD,4)


def double_nock(s):
    _arrow(s,(-44,-24),(17,48),-3,1.04)
    _arrow(s,(-16,-48),(45,24),3,1.04)
    for i in range(2):
        s.tube([(-6+8*i,-6-7*i,3),(5+8*i,7-7*i,4)],GEM,2.6,6)


def quick_draw(s):
    for side in (-1,1):
        blade(s,[(17,0,-4,6,4),(12,side*21,-4,7,5),(-2,side*36,-4,5,4),
                 (-17,side*42,-4,3,3),(-19,side*51,-4,.6,1)],SILVER)
        s.tube([(-17,side*42,-3),(-45,0,-3)], GOLD, 1.7, 6)
        for i in range(2):
            x = -45 + i*12
            s.cut([(x,side*22),(x+10,side*14),(x+6,side*22),(x+10,side*30)],
                  GEM,-4,0,(x+4,side*22,4))
    _arrow(s,(-46,0),(53,0),4,.92)


def piercing_points(s):
    # Two edge-on collars threaded by the same shaft.
    for x in (-15,15):
        start = len(s.bm.verts)
        s.tube([(x+u,v,10*cos(i*tau/24)) for i,(u,v) in enumerate(ellipse(0,0,11,34,24))],
               SILVER,4.8,loop=True)
        for side in (-1,1):
            s.jewel(x,side*34,1,5,6)
        _pose(s,start,34)
    _arrow(s,(-48,-32),(50,34),0,.99)


def long_flight(s):
    # A winged comet: common to both arrows and spells.
    for side in (-1,1):
        for i in range(3):
            blade(s,[(13,side*6,-4+i*3,4,3),(0,side*(16+i*2),i*3-4,6,4),
                     (-17,side*(20+i*6),i*3-4,6,4),(-51+i*9,side*(14+i*15),i*3-4,.5,1)],SILVER)
    s.cut([(-53,0),(16,12),(51,0),(16,-12)],GOLD,-6,1,(18,0,11))
    s.jewel(20,0,6,19,12,GEM,6)


def whirling_fury(s):
    for angle in (0,180):
        _sweep(s,0,0,-6,42,angle+50,angle+195,9)
        _sweep(s,0,0,-4,29,angle+92,angle+211,4,GEM)
    _sword(s,-37,d=5)


def cleaving_steel(s):
    # The two chased halves jump apart at the cut.
    for side in (-1,1):
        start = len(s.bm.verts)
        p = [(side*x,y) for x,y in [(15,35),(44,27),(39,-7),(19,-30),(23,-6),(15,7),(21,15)]]
        s.plate(p,STEEL,-10,-2,2,GOLD)
        blade(s,[(side*19,30,-2,4,4),(side*35,24,-2,6,5),(side*33,-2,-2,5,4),
                 (side*22,-24,-2,.7,1)], SILVER)
        s.jewel(side*33,19,2,5,6)
        _pose(s,start,-22)
    _sword(s,-22, d=4)


def heavy_arc(s):
    # The weight of a broad axe at the leading end of the sweep.
    _sweep(s,-1,-12,-5,54,207,63,8)
    _sweep(s,-1,-12,-6,42,183,79,4,GEM)
    start = len(s.bm.verts)
    s.tube([(0,-55,0),(0,-39,0),(0,42,0)],GOLD,[6,5,5])
    s.tube([(0,-51,0),(0,-21,0)],STEEL,6)
    for y in (-49,-35,-21):
        s.tube([(0,y-2,0),(0,y+2,0)],GOLD,7)
    s.cut([(-14,42),(10,35),(32,46),(38,18),(25,-11),(9,8),(-14,10)],
          STEEL,-6,2,(5,24,10))
    blade(s,[(30,48,3,.6,1),(35,31,3,7,5),(33,7,3,9,6),(23,-14,3,.7,1)],SILVER)
    s.jewel(0,24,6,10,12,GEM,6)
    _pose(s,start,-38,x=-4,y=-6)


def momentum(s):
    # A descending maul, with a bank of accelerating slipstreams.
    for i in range(3):
        x = -32+17*i
        blade(s,[(x-12,31+10*i,-4,.5,1),(x,19+8*i,-3,5,3),
                 (x+21,4,-3,6,4),(x+29,-6,-3,.7,1)],SILVER)
    start = len(s.bm.verts)
    s.tube([(0,-58,0),(0,-46,0),(0,24,0)],GOLD,[7,5,5])
    s.tube([(0,-48,0),(0,-24,0)],STEEL,6.5)
    s.loft([[(x,y+18,z) for y,z in [(-r,-7),(-r,5),(-r+6,10),(r-6,10),(r,5),(r,-7)]]
            for x,r in [(-34,18),(-26,21),(-22,15),(22,15),(26,21),(34,18)]],
           GOLD,[SILVER,GOLD,STEEL,GOLD,SILVER])
    for side in (-1,1):
        s.tube([(side*23,1,5),(side*23,8,10),(side*23,28,10),(side*23,35,5)],GOLD,2)
        for v in (10,26):
            s.jewel(side*18,v,9,3,3,SILVER,6)
    s.jewel(0,18,9,16,14,GEM,6)
    _pose(s,start,-122,x=-4,y=-12)


def heavy_robes(s):
    # Deep hood opening over a layered mantle, weighted pleats and a clasp.
    s.cut([(-29,12),(-18,42),(0,53),(18,42),(29,12),(0,-13)],SILVER,-8,-1,(0,24,10))
    s.cut([(-17,14),(-10,30),(0,38),(10,30),(17,14),(0,1)],STEEL,3,9,(0,18,11))
    s.plate([(-25,10),(25,10),(37,-40),(0,-51),(-37,-40)],STEEL,-9,-1,2,GOLD)
    for side in (-1,1):
        for i in (0,1):
            blade(s,[(side*(7+13*i),0,0,5,4),(side*(9+14*i),-24,1,7,5),
                     (side*(13+16*i),-44+4*i,1,6,4)],SILVER)
        s.cut([(0,3),(side*23,22),(side*42,10),(side*49,-21),(side*15,-9)],
              SILVER,-6,4,(side*28,7,14))
        s.tube([(side*3,4,8),(side*21,17,10),(side*39,10,8)],GOLD,2.2)
    s.jewel(0,-4,5,11,16,GEM,6)


def spell_siphon(s):
    # A stream from the spent spark curls into the bowl of the next cast.
    _flare(s,-19,27,-1,23)
    _flare(s,4,-7,5,17)
    blade(s,[(-19,27,-5,3,3),(1,35,-4,6,4),(25,31,-3,7,5),(34,20,-2,7,5),
             (28,7,0,5,4),(5,-6,1,1,2)],GEM)
    s.loft([[(x,y,z) for x,z in ellipse(0,0,r,r*.37,14)]
            for y,r in [(-51,21),(-45,19),(-40,7),(-30,7),(-23,24),(-14,36),(-9,37)]],
           STEEL,[GOLD,SILVER,GOLD,STEEL,SILVER,GOLD])
    s.jewel(0,-22,8,7,10)


def piercing_hex(s):
    # A hexagonal ward with the beam coming out in front of its rim.
    s.tube([(x-8,y,-4) for x,y in ellipse(0,0,32,45,6,pi/2)],SILVER,6,loop=True)
    s.tube([(x-8,y,0) for x,y in ellipse(0,0,25,36,6,pi/2)],GOLD,2.6,loop=True)
    for side in (-1,1):
        s.jewel(-8,44*side,-1,7,8,GEM,6)
        for flank in (-1,1):
            x = -8+flank*28
            s.cut([(x,side*12),(x-7,side*23),(x,side*33),(x+7,side*23)],
                  SILVER,-5,1,(x,side*23,7))
            s.jewel(x,side*23,5,4,5,GEM,4)
        s.cut([(-49,side*13),(-16,side*20),(-9,side*14)],GOLD,-6,0,(-19,side*16,5))
    s.cut([(-56,0),(-7,9),(54,0),(-7,-9)], GEM,-8,1,(9,0,9))
    _flare(s,25,0,6,24)


def ember_spread(s):
    # Forking tongues above a widening pair of blast fronts.
    for side in (-1,1):
        blade(s,[(0,-21,-4,5,3),(side*21,-9,-4,10,6),(side*28,11,-4,8,5),
                 (side*41,25,-4,.7,1)],SILVER)
        s.jewel(42*side,-7,-3,6,10,GEM,4)
    blade(s,[(-3,-23,3,6,4),(4,-9,3,15,7),(1,10,3,13,7),(-6,27,3,8,5),(6,49,3,.7,1)],GEM)
    _sweep(s,0,14,0,47,204,336,7)
    _sweep(s,0,14,-4,61,226,314,4,GOLD)


def bulwark(s):
    s.plate([(-37,-38),(-30,18),(-40,26),(-40,47),(-23,47),(-23,34),(-9,34),(-9,47),
             (9,47),(9,34),(23,34),(23,47),(40,47),(40,26),(30,18),(37,-38)],SILVER,-11,-2,2,GOLD)
    for v in (20,2,-16,-34):
        s.tube([(-33,v,-1),(33,v,-1)],STEEL,2,6)
    _shield(s,0,-16,3,27,33)
    s.jewel(0,-15,9,12,19,GEM,4)


def shield_force(s):
    _shield(s,-13,0,-4,34,46)
    for y in (-1,1):
        blade(s,[(-30,y*19,1,3,2),(-11,y*13,3,6,4),(9,0,4,3,2)], SILVER)
    s.ring(-9,0,6,15,3,GOLD,24)
    s.jewel(-9,0,5,13,15,GEM,6)
    for i in (-1,0,1):
        start = len(s.bm.verts)
        s.cut([(0,0),(18,9),(37,0),(18,-9)],SILVER,-7,1,(15,0,10))
        _pose(s,start,i*50,18,10*i)


# Projectile paths, advanced procs and the legendary combinations.
def spiral_shot(s):
    _arrow(s,(-39,-39),(40,40),0,1.07)
    start = len(s.bm.verts)
    points = []
    for i in range(37):
        t = i/36
        a = 4*pi*t
        points.append(((15+7*t)*cos(a), -42+70*t, 10*sin(a)))
    s.tube(points,GEM,[1+3.8*sin(pi*i/36)**.5 for i in range(37)])
    s.tube([(x,y,z+3.5) for x,y,z in points],GOLD,1.3,6)
    _pose(s,start,-45)


def split_fletching(s):
    for side in (-1,1):
        _arrow(s,(0,-9),(side*43,42),-4,.92,False)
        blade(s,[(side*2,-10,0,3,2),(side*12,-24,0,6,4),(side*20,-47,0,.7,1)],SILVER)
    s.tube([(0,-50,0),(0,-6,0)],GOLD,4)
    s.jewel(0,-12,1,10,12,GEM,6)


def bouncing_arrows(s):
    s.plate([(-31,-32),(31,-32),(23,-43),(-23,-43)],STEEL,-8,1,2,GOLD)
    _arrow(s,(-48,32),(-4,-26),-4,.75)
    _arrow(s,(0,-28),(45,46),1,1,False)
    _flare(s,0,-27,6,21)
    for side in (-1,1):
        s.jewel(side*25,-18,0,5,7,GEM,4)


def homing_fletching(s):
    # Hard turn into the sight, with the vanes following the bend.
    s.ring(19,18,-5,26,4.4,SILVER,28)
    s.jewel(19,18,-3,12,12)
    for i in range(4):
        start = len(s.bm.verts)
        s.cut([(-5,27),(0,16),(5,27),(0,36)],GOLD,-6,0,(0,27,6))
        _pose(s,start,90*i,19,18)
    s.tube([(-27,-45,-2),(-40,-29,-2),(-42,-10,-2),(-34,6,-2),(-23,12,-2)],
           GOLD,[3,4.5,5,5,4])
    for offset in (-1,1):
        s.cut([(-23,-47),(-22+offset*13,-47),(-37+offset*10,-22),(-41,-20)],
              SILVER,-7,-1,(-32+offset*6,-35,4))
    _arrow(s,(-30,11),(14,18),3,.88,False)


def ricochet_rounds(s):
    # Two changes of direction, with a round shot leaving the last facet.
    points = [(-46,-22),(-18,29),(9,-28),(40,24)]
    for i,((x,y),(u,v)) in enumerate(zip(points,points[1:])):
        blade(s,[(x,y,-4,1,2),((x+u)/2,(y+v)/2,-3,5+i,4),(u,v,-3,3,3)],SILVER)
    for x,y in points[1:3]:
        sign = 1 if y>0 else -1
        s.tube([(x-18,y+sign*12,-3),(x+18,y+sign*12,-3)],GOLD,4)
        _flare(s,x,y,1,17)
    s.jewel(40,24,-5,14,14)
    s.ring(40,24,0,14,2,GOLD,18)


def _bolt(s, k, x, y, z):
    start = len(s.bm.verts)
    p = [(6,44),(31,44),(7,9),(27,11),(-17,-49),(-7,-9),(-29,-12)]
    s.plate(p,GOLD,-6,1,1.6,STEEL)
    s.cut([(6,42),(28,42),(4,7),(-26,-9)],SILVER,0,2,(3,19,10))
    s.cut([(-25,-9),(5,6),(23,9),(-14,-42),(-4,-6)],SILVER,0,2,(1,-2,10))
    s.jewel(-2,0,6,6,8,GEM,4)
    s.bm.verts.ensure_lookup_table()
    for i in range(start,len(s.bm.verts)):
        v = s.bm.verts[i]
        a,b,d = v.co
        v.co = x+k*a,y+k*b,z+d*k


def overcharge(s):
    # A burst breaking through a split accumulator.
    for side in (-1,1):
        _sweep(s,0,0,-6,35,90*side,90*side+121,8,GEM)
        for i in range(3):
            start = len(s.bm.verts)
            s.cut([(29,0),(39,7),(56,0),(39,-7)],GOLD,-7,-2,(41,0,5))
            _pose(s,start,(side-1)*90+36*i-36)
    _bolt(s,1.12,0,0,2)


def chain_cast(s):
    # Three articulated oval links with a flash at either free end.
    for i in (-1,0,1):
        start = len(s.bm.verts)
        s.tube([(x,y+30*i,x*(.48 if i else -.48)) for x,y in ellipse(0,0,13,22,24)],
               GOLD if i else SILVER, 5.5, loop=True)
        _pose(s,start,-43)
    for side in (-1,1):
        _flare(s,side*30,side*32,6,23)
    s.jewel(0,0,-2,7,9,GEM,4)


def arcane_surge(s):
    s.tube([(0,-51,0),(0,-25,0),(0,-9,0)],STEEL,[7,7,12])
    for v in (-46,-34,-22):
        s.tube([(0,v-2,0),(0,v+2,0)],GOLD,8.5)
    for side in (-1,1):
        blade(s,[(0,-20,-3,6,5),(side*21,-6,-2,10,6),(side*29,17,-2,6,4),
                 (side*27,41,-1,.6,1)],SILVER)
        s.cut([(side*x,y) for x,y in [(28,-18),(46,11),(42,-5),(53,-1),(35,-29),(39,-12)]],
              GEM,-6,0,(side*40,-9,7))
        for x,y in [(19,-9),(27,12)]:
            s.jewel(side*x,y,2,5,7,GEM,6)
    _flare(s,0,18,2,34,GOLD)
    s.jewel(0,18,6,14,25,GEM,6)


def shield_wall(s):
    for side in (-1,1):
        start = len(s.bm.verts)
        _shield(s,0,0,-7,23,34)
        s.cut([(-5,22),(5,22),(3,-12),(0,-22),(-3,-12)],SILVER,-4,0,(0,5,6))
        _pose(s,start,-side*14,side*31,4)
    _shield(s,0,-3,3,28,44)
    s.cut([(0,32),(10,2),(0,-37),(-10,2)],SILVER,6,10,(0,2,17))
    s.jewel(0,2,14,11,14,GEM,4)


def whirlwind_edge(s):
    # Three curved sabres interlock at the hub of the whirlwind.
    for i in range(3):
        start = len(s.bm.verts)
        blade(s,[(9,9,-4,4,3),(24,13,-3,10,6),(36,26,-1,11,7),
                 (34,40,0,6,4),(20,52,1,.6,1)],SILVER)
        s.tube([(11,23,1),(20,10,2),(24,0,1)], GOLD,[2.3,5,2.3])
        s.jewel(19,11,5,6,7,GEM,6)
        _sweep(s,0,0,-7,48,-47,27,4,GOLD)
        _pose(s,start,120*i)
    s.ring(0,0,1,13,4,GOLD,20)
    s.jewel(0,0,2,12,12,GEM,6)


def magical_nock(s):
    # Enchanted string lifting a feathered shaft into place, hands free.
    for side in (-1,1):
        blade(s,[(0,3,-7,5,4),(side*22,8,-7,6,5),(side*39,-1,-7,5,4),
                 (side*49,-16,-7,.6,1)],SILVER)
        s.tube([(side*46,-12,-5),(0,-41,-4)],GOLD,2)
        _flare(s,side*30,22,-1,15)
    _arrow(s,(0,-40),(0,54),3,1.17)
    s.tube([(x,y-35,6*sin(i*tau/24)+4) for i,(x,y) in enumerate(ellipse(0,0,26,11,24))],
           GEM,3.4,loop=True)


def bloodstorm(s):
    for i in range(3):
        start = len(s.bm.verts)
        _sweep(s,0,0,-6,42,-20,87,9)
        _drop(s,24,8,2,11)
        s.jewel(40,-14,0,5,7,GEM,4)
        _pose(s,start,120*i)
    _drop(s,0,0,6,10)


def spellstorm(s):
    # Two successive flashes from a crown of thunderheads.
    for x,y,r in [(-30,21,18),(29,19,20),(0,28,25)]:
        s.jewel(x,y,-10,r,r,SILVER,10)
    _bolt(s,.6,-19,-10,-3)
    _bolt(s,.75,16,-16,2)
    _flare(s,0,27,7,23,GOLD)
    for side in (-1,1):
        s.jewel(side*39,-13,-1,5,9,GEM,4)


def hunters_focus(s):
    # A fan of three shafts converges through a hunter's sight.
    s.ring(0,-14,-8,33,4.6,GOLD,32)
    for side in (-1,1):
        s.tube([(side*25,-14,-3),(side*45,-14,-3)],SILVER,3.3)
        _arrow(s,(side*45,31),(side*10,-25),-2,.8)
    _arrow(s,(0,51),(0,-42),5,1.06)
    s.jewel(0,-23,12,7,9,GEM,4)


RECIPES = {
    'echo_cast': echo_cast, 'focused_force': focused_force, 'broad_arc': broad_arc,
    'bloodletting': bloodletting, 'serrated_edge': serrated_edge, 'opening_vein': opening_vein,
    'arcane_focus': arcane_focus, 'spell_cast': spell_cast, 'guardians_instinct': guardians_instinct,
    'double_nock': double_nock, 'quick_draw': quick_draw, 'piercing_points': piercing_points,
    'long_flight': long_flight, 'whirling_fury': whirling_fury, 'cleaving_steel': cleaving_steel,
    'heavy_arc': heavy_arc, 'momentum': momentum, 'heavy_robes': heavy_robes,
    'spell_siphon': spell_siphon, 'piercing_hex': piercing_hex, 'ember_spread': ember_spread,
    'bulwark': bulwark, 'shield_force': shield_force, 'spiral_shot': spiral_shot,
    'split_fletching': split_fletching, 'bouncing_arrows': bouncing_arrows,
    'homing_fletching': homing_fletching, 'ricochet_rounds': ricochet_rounds,
    'overcharge': overcharge, 'chain_cast': chain_cast, 'arcane_surge': arcane_surge,
    'shield_wall': shield_wall, 'whirlwind_edge': whirlwind_edge, 'magical_nock': magical_nock,
    'bloodstorm': bloodstorm, 'spellstorm': spellstorm, 'hunters_focus': hunters_focus,
}

TINTS = {
    'echo_cast': '61ecff', 'focused_force': 'ff8648', 'broad_arc': 'ffb343',
    'bloodletting': 'ff2444', 'serrated_edge': 'f32b39', 'opening_vein': 'f71c50',
    'arcane_focus': 'b875ff', 'spell_cast': '74abff', 'guardians_instinct': '31e7d4',
    'double_nock': '9cf869', 'quick_draw': 'dcfa67', 'piercing_points': '53eec7',
    'long_flight': '72dcff', 'whirling_fury': 'ff772d', 'cleaving_steel': '6ccdff',
    'heavy_arc': 'ff8c39', 'momentum': 'ffb745', 'heavy_robes': 'ac68ff',
    'spell_siphon': 'db79ff', 'piercing_hex': 'ab66ff', 'ember_spread': 'ff5722',
    'bulwark': '56b6ff', 'shield_force': 'ffae35', 'spiral_shot': '44ffd0',
    'split_fletching': '95fa58', 'bouncing_arrows': 'a3fc69',
    'homing_fletching': 'ff6246', 'ricochet_rounds': '55e8ff',
    'overcharge': 'ffbe23', 'chain_cast': '52faff', 'arcane_surge': 'd162ff',
    'shield_wall': '3dccff', 'whirlwind_edge': '65e5ff', 'magical_nock': 'af81ff',
    'bloodstorm': 'ff1635', 'spellstorm': '974fff', 'hunters_focus': '84ff61',
}
