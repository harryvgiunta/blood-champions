"""Original Black Sanctuary cartoons and glass. Run python tools/sanctuary_glass.py.

Offline; authored with Python 3.13, Pillow 12.1.1 and numpy 2.4.3. Coordinates
are in final texels, +y down. The paths are the master drawings, not traced
or imported outlines. The only outputs are the three opaque sRGB lancets.
"""
from math import atan2, cos, hypot, pi, sin, tau
from pathlib import Path
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, PngImagePlugin


DEST = Path(__file__).resolve().parents[1] / 'assets/world/sanctuary'
W, H, AA = 512, 1024, 4
LEAD = '#100c17'
NIGHT, INK, SLATE, VIOLET = '#201627', '#302037', '#524059', '#753854'
WINE, RUBY, RED, SCARLET = '#570f29', '#a70e29', '#db1128', '#ff381c'
FIRE, HONEY, SUN, CREAM = '#ff6413', '#ffa321', '#ffda59', '#fff3bf'
BRONZE, OCHRE, GOLD, LIGHT = '#824022', '#c27529', '#f5b647', '#ffe391'
BONE, SKIN, SHADE, CLAY = '#fff0cd', '#efb576', '#c76e4b', '#88373b'
NAVY, BLUE, AZURE, TEAL, ICE = '#101e40', '#153e85', '#1777b4', '#20bbc0', '#bcf9e6'


def polar(x, y, radius, angle):
    return x + radius*cos(angle), y + radius*sin(angle)


class Cartoon:
    """A glazier's drawing. Local frames can be reflected about their y axis."""
    def __init__(self, image, origin=(0, 0), u=(1, 0), v=(0, 1)):
        self.pen = ImageDraw.Draw(image)
        self.image = image
        self.x, self.y = origin
        self.u, self.v = u, v
        self.scale = hypot(*u)

    def point(self, x, y):
        return (self.x + self.u[0]*x + self.v[0]*y,
                self.y + self.u[1]*x + self.v[1]*y)

    def at(self, x=0, y=0, angle=0, scale=1, flip=False):
        c, s = scale*cos(angle), scale*sin(angle)
        f = -1 if flip else 1
        return Cartoon(self.image, self.point(x, y),
                       tuple(f*(a*c+b*s) for a, b in zip(self.u, self.v)),
                       tuple(b*c-a*s for a, b in zip(self.u, self.v)))

    def pair(self, x=256):
        return self, self.at(2*x, flip=True)

    def draw(self, points, fill, width, stroke, closed):
        # A pair is a corner, four/six values a quadratic/cubic Bezier.
        pts = []
        for p in points:
            if len(p) > 2:
                a, b = pts[-1]
                c, d = self.point(*p[:2])
                e, f = self.point(*p[2:4])
                g, h = self.point(*p[-2:])
                n = max(5, int((hypot(a-c, b-d)+hypot(c-e, d-f)+hypot(e-g, f-h))**.6))
                for i in range(1, n):
                    t, k = i/n, 1-i/n
                    if len(p) == 4:
                        pts.append((k*k*a+2*k*t*c+t*t*e, k*k*b+2*k*t*d+t*t*f))
                    else:
                        pts.append((k**3*a+3*k*k*t*c+3*k*t*t*e+t**3*g,
                                    k**3*b+3*k*k*t*d+3*k*t*t*f+t**3*h))
            pts.append(self.point(*p[-2:]))
        xy = [(round(a*AA), round(b*AA)) for a, b in pts]
        if fill:
            self.pen.polygon(xy, fill)
        if width:
            if closed:
                xy.append(xy[0])
            self.pen.line(xy, stroke, max(1, round(width*AA*self.scale)), joint='curve')

    def pane(self, fill, *points, w=4, ink=LEAD):
        self.draw(points, fill, w, ink, True)

    def line(self, width, *points, c=LEAD):
        self.draw(points, None, width, c, False)

    def disc(self, x, y, radius, fill, w=3, ink=LEAD):
        a, b = self.point(x, y)
        r = radius*self.scale
        box = tuple(round(t*AA) for t in (a-r, b-r, a+r, b+r))
        self.pen.ellipse(box, fill, ink if w else None, round(w*AA*self.scale))

    def gilt(self, *points, width=5):
        self.line(width+5, *points)
        self.line(width, *points, c=OCHRE)
        self.line(width*.44, *points, c=LIGHT)


def jewel(p, x, y, r, color, shine, aspect=1.45):
    h = r*aspect
    p.pane(color, (x, y-h), (x+r, y), (x, y+h), (x-r, y), w=min(3, r*.3))
    p.pane(shine, (x, y-h*.76), (x+r*.5, y), (x-r*.71, y), w=0)
    p.pane(CREAM, (x, y-h*.76), (x-r*.45, y), (x-r*.71, y), w=0)
    p.line(1, (x+r*.54, y+1), (x, y+h*.76), c=shine)


def rose(p, x, y, size, color, shine):
    q = p.at(x, y, scale=size/60)
    q.disc(0, 0, 62, GOLD, 5)
    q.disc(0, 0, 52, NIGHT)
    for i in range(8):
        t = q.at(angle=i*pi/4)
        t.pane(color if i%2 else shine, (0, -50), (20, -36, 15, -20, 0, -12),
               (-15, -20, -20, -36, 0, -50), w=3)
        t.pane(CREAM if i%2 == 0 else GOLD, (0, -40), (5, -26), (0, -12), (-5, -26), w=1.7)
        t.disc(21, -51, 3, LIGHT, 0)
    q.disc(0, 0, 19, GOLD)
    jewel(q, 0, 0, 12, color, shine, 1.12)


def nimbus(p, x, y, r, panes, spokes=32):
    # Double aureole with alternating narrow and broad rays and punched border.
    p.disc(x, y, r+4, NIGHT, 4)
    p.disc(x, y, r-1, GOLD, 3)
    p.disc(x, y, r-7, WINE, 3)
    for i in range(spokes*2):
        a = tau*i/(spokes*2)
        p.disc(*polar(x, y, r-15, a), 4.5 if i%2 else 6, LIGHT if i%2 else HONEY, 1.7)
    p.disc(x, y, r-21, LIGHT)
    for i in range(spokes):
        a = tau*i/spokes
        b = tau*(i+1)/spokes
        p.pane(panes[i % len(panes)], (x, y), polar(x, y, r-29, a),
               polar(x, y, r-29, b), w=2.7)
    p.disc(x, y, (r-29)*.78, None, 2.2)


def field(p, rng, colors, shine):
    # Quarry glass in offset ranks, leaded at the cusps.
    for j in range(-1, 16):
        for i in range(-1, 6):
            x, y = i*102+51*(j%2), 72*j
            p.pane(rng.choice(colors), (x, y-72), (x+51, y), (x, y+72), (x-51, y))
            if (j+i)%3 == 0:
                p.pane(shine, (x, y-27), (x+3, y-4), (x+15, y), (x+3, y+4),
                       (x, y+27), (x-3, y+4), (x-15, y), (x-3, y-4), w=1.6)


R = W*(.68**2+.5**2)
SPRING = .68*W


def arch(d):
    r = R-d
    a = -np.arccos((R-256)/r)
    return [(R-r*cos(t), SPRING+r*sin(t)) for t in np.linspace(a, 0, 85)] + [(d, H-d)]


def border(p, color, shine):
    # A continuous stringcourse follows the same two circle centres as the mesh.
    for d, width, tone in [(20, 45, LEAD), (19, 35, GOLD), (19, 29, LEAD),
                           (19, 23, color), (36, 2, CREAM)]:
        left = arch(d)
        p.line(width, *left, *((W-x, y) for x, y in left[::-1]), left[0], c=tone)
    for q in p.pair():
        r = R-19
        arc = r*float(np.arccos((R-256)/r))
        length = arc+H-19-SPRING
        step = length/16
        for i in range(1, 17):
            t = i*step-arc
            a = min(t/r, 0)
            f = q.at(R-r*cos(a), SPRING+r*sin(a)+max(0, t), -a)
            f.pane(shine, (0, -step), (-19, -step*.66, -7, -step*.53, 0, -step*.5),
                   (16, -step*.4, 9, -14, 0, 0), (3, -step*.44, -13, -step*.33, 0, -step), w=2)
            f.line(2, (0, -step), (22, -step*.57, -22, -step*.43, 0, 0), c=LIGHT)
            f.disc(0, 0, 12, GOLD, 2.5)
            f.disc(0, 0, 6, shine if i%2 else RED, 2)
            f.disc(-2, -2, 1.8, CREAM, 0)
        for i in range(4):
            x = 57+i*53
            q.pane(GOLD, (x-24, 1005), (x, 993), (x+24, 1005), (x, 1017), w=2)
            jewel(q, x, 1005, 7, color, shine, 1.1)
        # Cusped spandrels at the foot.
        q.pane(NIGHT, (38, 886), (56, 954, 109, 946, 131, 940),
               (121, 962, 159, 980, 192, 986), (38, 986))
        q.gilt((38, 886), (56, 954, 109, 946, 131, 940), (121, 962, 159, 980, 192, 986))
        q.gilt((42, 981), (118, 931, 113, 993, 85, 971), width=3)
        rose(q, 60, 962, 20, color, shine)
        q.pane(NIGHT, (256, 51), (179, 87), (144, 140), (184, 106, 202, 205, 256, 212))
        q.gilt((123, 158), (158, 93, 207, 200, 256, 211))
        q.pane(GOLD, (204, 144), (146, 125, 157, 81, 222, 91),
               (183, 91, 154, 127, 204, 144), w=2)
        q.disc(172, 115, 8, shine)
    rose(p, 256, 128, 72, color, shine)
    jewel(p, 256, 44, 12, RED, FIRE)
    jewel(p, 256, 211, 10, color, shine)
    rose(p, 256, 984, 34, color, shine)


def flame(p, x, y, height, breadth, flip=False, hot=False):
    """Three nested pieces of streaky flashed glass; (x,y) is the root."""
    q = p.at(x, y, flip=flip)
    for i, tone in enumerate((SCARLET, HONEY, CREAM) if hot else (RUBY, FIRE, SUN)):
        h = height*(1-.22*i)
        b = breadth*(1-.26*i)
        q.pane(tone, (0, 0), (-b*1.6, -h*.16, -b*.69, -h*.39, -b, -h*.62),
               (-b*.65, -h*.57, -b*.5, -h*.45), (-b*.7, -h*.72, b*.52, -h*.79, b*.31, -h),
               (b, -h*.78, -b*.12, -h*.57, b*.52, -h*.4), (b*.64, -h*.54, b, -h*.56),
               (b*.62, -h*.4, b*1.56, -h*.23, 0, 0), w=(4, 2.8, 1.5)[i])


def throne(p, rng):
    field(p, rng, [WINE, RUBY, RED, SCARLET], LIGHT)
    nimbus(p, 256, 421, 214, [FIRE, HONEY, SCARLET, CREAM], 36)
    for q in p.pair():
        # Pinnacled seat, ermine mantle and high collar.
        q.pane(BRONZE, (28, 768), (46, 436), (77, 324), (116, 464), (125, 767))
        q.pane(GOLD, (57, 660), (77, 365), (99, 659))
        jewel(q, 77, 423, 14, RUBY, SCARLET, 2.4)
        q.pane(WINE, (0, 1024), (22, 625), (45, 572, 174, 562), (120, 488),
               (256, 606), (256, 1024), w=8)
        q.pane(NIGHT, (256, 755), (167, 648, 100, 499, 91, 451),
               (136, 510, 215, 551), (256, 540))
        q.gilt((256, 755), (167, 648, 100, 499, 91, 451), width=11)
        q.pane(RUBY, (256, 836), (73, 659), (95, 963), (256, 1024))
        q.pane(RED, (37, 771), (56, 637), (157, 692), (94, 709))
        q.pane(SCARLET, (30, 895), (86, 706), (117, 700), (62, 890))
        q.pane(CREAM, (25, 683), (51, 556, 164, 608), (222, 691),
               (149, 655, 103, 663, 25, 737), w=6)
        for i in range(5):
            q.at(61+i*29, 660-24*sin(i*.7), i*.26-.6).pane(NIGHT, (0, -13),
                        (-7, 10), (0, 6), (7, 10), w=1)
        q.gilt((35, 729), (103, 663, 149, 655, 222, 691), width=9)
        rose(q, 118, 666, 40, RUBY, SCARLET)
        q.line(9, (118, 703), (162, 752, 256, 729))
        for i in range(11):
            t = i/10
            q.disc(118+88*t+50*t*t, 703+98*t-72*t*t, 6, LIGHT, 2)
        # Two ivory croziers bend down from behind the temples.
        q.pane(BRONZE, (192, 508), (59, 471, 55, 318, 140, 245),
               (115, 355, 129, 389, 191, 396), w=7)
        q.pane(BONE, (163, 464), (82, 417, 86, 320, 140, 245),
               (113, 349, 135, 381, 175, 392), w=3)
        for i in range(6):
            t = i/6
            q.line(2.6, (92+31*t**3+18*(1-t)**3, 296+146*t),
                   (113+24*t**2, 280+106*t, 130+28*t**3, 296+91*t))
    # Long black, four-pronged jaw with cheek fins.
    p.pane(NIGHT, (256, 320), (147, 362), (166, 503), (256, 642),
           (346, 503), (365, 362), w=8)
    for q in p.pair():
        q.pane(INK, (158, 387), (256, 429), (256, 467), (218, 441), (175, 436))
        q.pane(RUBY, (145, 363), (239, 407), (249, 447), (173, 404), w=3)
        q.pane(RED, (162, 379), (209, 413), (183, 405), w=1)
        q.pane(LEAD, (161, 403), (248, 445), (239, 475), (186, 458), w=1)
        q.pane(FIRE, (175, 416), (242, 447), (234, 459), (201, 454, 175, 416), w=0)
        q.pane(CREAM, (181, 421), (241, 447), (229, 469, 199, 454, 181, 421), w=0)
        q.pane(VIOLET, (137, 432), (219, 471), (241, 503), (197, 488), (183, 523), w=4)
        q.pane(SCARLET, (146, 440), (215, 469), (183, 469), w=2)
        q.pane(BRONZE, (180, 482), (220, 526), (224, 563), (198, 545))
        q.pane(INK, (200, 528), (253, 563), (244, 621), w=3)
        q.pane(RUBY, (210, 559), (239, 589), (244, 622), w=2)
        q.pane(GOLD, (256, 429), (232, 492), (256, 502), w=3)
        q.pane(WINE, (256, 514), (197, 493), (227, 553), (256, 566), w=3)
        q.pane(LEAD, (256, 520), (203, 499), (228, 550), (256, 555), w=2)
        q.line(2, (204, 500), (236, 513), (256, 518), c=SCARLET)
        for i in range(4):
            x = 210+i*12
            y = 505+4*i
            q.pane(CREAM, (x, y), (x+13, y+4), (x+11, y+(35 if i == 0 else 19)), w=1.2)
            q.pane(GOLD, (x+5, y+31), (x+10, y+17), (x+15, y+33), w=1.2)
        q.line(2, (181, 480), (202, 529), (230, 558), c=OCHRE)
        q.pane(VIOLET, (224, 552), (249, 569), (240, 586), w=2)
    jewel(p, 256, 587, 9, RED, FIRE, 4)
    # A five-spired mitre, claviform finials and cabochons.
    for q in p.pair():
        q.pane(GOLD, (256, 431), (151, 368), (131, 282), (193, 343), (185, 240),
               (232, 313), (256, 212), w=5)
        q.pane(BRONZE, (256, 402), (163, 354), (142, 305), (208, 370),
               (195, 267), (242, 360), (256, 259), w=2)
        q.gilt((145, 320), (163, 371, 203, 341, 256, 399), width=6)
        for x, y, r in [(131, 282, 9), (185, 240, 10), (184, 361, 11), (213, 374, 13)]:
            q.disc(x, y, r, LIGHT, 2)
            q.disc(x, y, r*.6, RED, 1)
        jewel(q, 204, 319, 7, RUBY, SCARLET, 3.4)
    jewel(p, 256, 350, 34, GOLD, LIGHT, 2.36)
    jewel(p, 256, 351, 22, RUBY, SCARLET, 2.47)
    jewel(p, 256, 350, 8, FIRE, CREAM, 2.5)
    # A flaming ruby cradled between gauntlets.
    nimbus(p, 256, 825, 124, [RED, WINE, RUBY, SCARLET], 24)
    flame(p, 256, 807, 190, 56, hot=True)
    for q in p.pair():
        q.pane(GOLD, (256, 920), (184, 809), (221, 765), (256, 780))
        q.pane(RED, (256, 899), (198, 810), (223, 779), (256, 792), w=3)
        q.pane(WINE, (256, 899), (198, 810), (229, 818), w=2)
        q.pane(FIRE, (223, 779), (229, 818), (198, 810), w=2)
        q.pane(INK, (42, 944), (67, 841), (137, 823), (196, 889),
               (247, 913), (201, 940, 146, 918), (135, 999), w=6)
        for i in range(4):
            x, y = 78+23*i, 829+16*i
            f = q.at(x, y, angle=.3*i-.45)
            f.pane(SLATE, (-18, 18), (-15, -29), (0, -56), (15, -23), (18, 35), w=4)
            f.pane(GOLD, (-15, -29), (-9, -65, 26, -89), (13, -47, 14, -22), w=3)
            f.line(2, (-9, -13), (8, -5), c=LIGHT)
        q.pane(RUBY, (34, 938), (46, 886), (176, 954), (169, 994), (38, 996))
        q.gilt((44, 889), (176, 954), width=12)
        jewel(q, 109, 921, 15, RED, FIRE)
    jewel(p, 256, 830, 25, SCARLET, HONEY, 2.1)
    border(p, RUBY, SCARLET)


def soul(p, hair, strand, cry=True):
    """A saint-like profile. Tilt the entire neck and skull, not just the eyes."""
    p.pane(SHADE, (-61, 78), (-26, 5), (16, 20), (22, 80), (1, 105))
    p.pane(SKIN, (-29, 83), (-14, 14), (17, 30), (13, 62), (19, 79), w=2)
    p.pane(hair, (-38, 77), (-68, 66, -46, 46, -72, 24),
           (-50, 28, -57, -12, -51, -32), (-37, -77, 28, -76, 40, -31),
           (8, -26), (-19, 25), (-29, 47, -19, 66, -38, 77))
    p.pane(SKIN, (-31, -7), (-34, -44, 20, -58, 39, -36), (46, -24, 40, -12),
           (55, 5), (42, 9), (45, 16), (40, 21), (44, 26), (42, 31),
           (49, 45, 34, 49), (3, 46, -13, 26), (-29, 29, -37, 8, -31, -7), w=4.5)
    p.pane(BONE, (8, -37), (36, -43, 41, -23), (35, -13), (50, 4),
           (38, 4), (31, -5), (9, -6), (24, -20), w=0)
    p.pane(BONE, (7, 5), (32, 1), (35, 9), (17, 11), (4, 21), w=0)
    p.pane(SHADE, (4, -19), (33, -13), (20, 4), (8, 0), w=0)
    p.pane(CLAY, (-18, 13), (-6, 5), (-1, 23), (23, 44), (4, 40, -18, 13), w=0)
    p.line(3, (-27, 12), (-31, -6, -17, 2, -18, 12), (-22, 10))
    p.pane(LEAD, (4, -22), (12, -32, 31, -17, 38, -19), (31, -11, 10, -23, 4, -22), w=1)
    p.line(3, (6, -11), (23, -1, 33, -10))
    p.line(1.5, (14, -3), (21, 0), (28, -2), c=CLAY)
    p.line(2, (44, 7), (38, 8, 35, 5))
    if cry:
        p.pane(LEAD, (45, 16), (28, 11, 23, 21, 25, 31), (36, 26, 43, 30), w=2)
        p.line(3, (32, 17), (41, 18), c=BONE)
        p.line(2, (27, 31), (38, 29), c=RED)
    else:
        p.line(3, (23, 24), (32, 18, 44, 21))
        p.line(2, (33, 26), (40, 26), c=CLAY)
    p.line(4, (29, 39), (39, 41), c=BONE)
    # Waves and enameled strands.
    p.pane(hair, (41, -47), (17, -63, 9, -51, -20, -40), (-44, -24, -22, -7, -43, 13),
           (-10, 7, -20, -35, 13, -31), (25, -29, 41, -34, 41, -47), w=3)
    p.line(4, (35, -45), (7, -37, -17, -53, -35, -6), c=strand)
    p.line(3, (-46, -29), (-58, 14, -28, 29, -49, 48), c=strand)
    p.line(2, (-32, 21), (-40, 33, -23, 61, -43, 69), c=strand)


def chain(p, start, end, count, sag=0, size=1):
    """Consecutive oval links shown alternately broadside and edge-on."""
    x, y = start
    dx, dy = end[0]-x, end[1]-y
    for parity in (0, 1):
        for i in range(parity, count, 2):
            t = (i+.5)/count
            slope = dy+4*sag*(1-2*t)
            q = p.at(x+t*dx, y+t*dy+4*sag*t*(1-t), atan2(slope, dx), size)
            a = hypot(dx, slope)/(count*size)*.69
            if parity:
                q.line(13, (-a, 0), (a, 0))
                q.line(8, (-a, 0), (a, 0), c=GOLD)
                q.line(3, (-a, -2), (a, -2), c=CREAM)
            else:
                ring = [(-a, 0), (-a, -12, a, -12, a, 0), (a, 12, -a, 12, -a, 0)]
                q.line(13, *ring)
                q.line(8, *ring, c=LIGHT)
                q.line(3, *ring[:2], c=CREAM)


def cuff(p):
    p.pane(SLATE, (-24, -16), (0, -9, 25, -16), (28, 16), (0, 22, -28, 16))
    p.gilt((-24, -16), (0, -9, 25, -16), width=4)
    p.gilt((-28, 16), (0, 22, 28, 16), width=4)
    for x in (-16, 16):
        p.disc(x, 1, 4, CREAM, 1.5)
    jewel(p, 0, 3, 8, RUBY, SCARLET)


def reach(p):
    # Open hand, thumb on the right, fingers reaching away from the wrist.
    p.pane(SKIN, (-16, 10), (-20, -15), (-34, -40), (-33, -52, -27, -49),
           (-17, -35), (-26, -67), (-23, -78, -17, -70), (-7, -41), (-10, -76),
           (-4, -88, 0, -78), (3, -40), (11, -71), (19, -78, 20, -67),
           (14, -30), (32, -45, 36, -37), (24, -22, 23, -7, 14, 1), (13, 12), w=3.7)
    p.pane(BONE, (6, 0), (0, -22, 14, -25), (24, -35), (13, -11), w=0)
    p.line(2, (10, -27), (-1, -27, -12, -18), c=CLAY)
    p.line(2, (-13, -11), (1, -8), c=SHADE)


def prisoner(p, bowed):
    # Loose tunic forms a single U with the raised sleeves.
    p.pane(BLUE, (20, 1022), (82, 824), (25, 702), (44, 609), (85, 627),
           (95, 687), (151, 766), (190, 692), (195, 608), (239, 599),
           (250, 710), (217, 814), (266, 1018), w=6)
    p.pane(AZURE, (55, 666), (75, 661), (88, 704), (150, 793), (98, 788), w=3)
    p.pane(TEAL, (209, 660), (242, 645), (227, 742), (188, 812), (152, 811), w=3)
    for x, y, a in [(62, 607, -.15), (214, 597, .14)]:
        t = p.at(x, y, a)
        t.pane(SHADE, (-17, -17), (14, -16), (21, 51), (-23, 51))
        t.pane(SKIN, (-11, 0), (10, 10), (8, 50), (-14, 50), w=0)
        reach(t.at(0, -6, -.08, .87, x > 100))
        cuff(t)
    p.pane(NAVY, (40, 1000), (92, 832), (71, 732), (146, 794),
           (233, 732), (210, 840), (267, 1012))
    if bowed:
        soul(p.at(143, 701, .32, .94), BRONZE, HONEY, False)
    else:
        soul(p.at(150, 698, -.61, .99), NIGHT, VIOLET)
    p.pane(TEAL, (46, 718), (130, 796, 225, 739), (167, 799, 152, 846),
           (114, 820, 73, 789, 46, 718), w=4)
    p.gilt((65, 734), (140, 790, 219, 743), width=4)
    p.pane(BLUE, (145, 807), (181, 805, 223, 770), (199, 852), (249, 986), (91, 983))
    p.pane(AZURE, (67, 974), (115, 876, 88, 794), (140, 833), (116, 979))
    p.pane(TEAL, (117, 985), (152, 926, 157, 837), (182, 793), (170, 894, 221, 983))
    p.line(5, (154, 813), (194, 859, 205, 941))
    p.line(4, (91, 838), (54, 895))
    p.line(3, (83, 953), (118, 888, 107, 828), c=ICE)
    p.line(4, (158, 957), (176, 938, 167, 898), c=ICE)


def chains(p, rng):
    field(p, rng, [BLUE, NAVY, AZURE, BLUE], ICE)
    nimbus(p, 256, 355, 164, [SCARLET, HONEY, FIRE, SUN], 26)
    for q in p.pair():
        flame(q, 134, 765, 300, 83, True)
        # The ring keeper leans out of the red roundel.
        q.pane(WINE, (256, 687), (160, 534), (37, 487), (94, 317), (105, 367),
               (137, 330), (139, 374), (256, 352), w=7)
        q.pane(RED, (41, 481), (102, 350), (97, 399), (155, 370), (117, 457))
        q.pane(INK, (256, 559), (169, 502), (135, 394), (256, 451))
        q.gilt((142, 405), (186, 526, 256, 536), width=6)
        q.pane(LEAD, (218, 316), (135, 350, 68, 264, 137, 157),
               (128, 256, 188, 246, 211, 257), w=7)
        q.pane(SLATE, (185, 310), (105, 294, 94, 237, 134, 171),
               (102, 252, 158, 275, 191, 273), w=3)
        q.line(4, (132, 182), (101, 278, 157, 291, 181, 296), c=HONEY)
        for j in range(3):
            q.gilt((144+j*18, 294+j*9), (163+j*15, 245+j*4), width=4)
        q.pane(RED, (209, 339), (135, 341), (103, 289), (191, 309))
        q.pane(INK, (119, 305), (172, 324), (150, 331), w=2)
    p.pane(RUBY, (256, 229), (174, 253), (158, 325), (185, 401), (227, 449),
           (285, 449), (327, 401), (354, 325), (338, 253), w=7)
    for q in p.pair():
        q.pane(RED, (256, 246), (202, 265), (234, 287), (256, 331), w=3)
        q.pane(LEAD, (167, 283), (246, 322), (229, 355), (196, 337), w=4)
        q.pane(SUN, (182, 298), (238, 325), (207, 348, 182, 298), w=0)
        q.disc(214, 322, 6, CREAM, 0)
        q.pane(SCARLET, (164, 271), (234, 294), (243, 315), (181, 292), w=3)
        q.pane(RED, (168, 320), (217, 347), (203, 385), (177, 358), w=3)
        q.pane(LEAD, (196, 366), (256, 391), (256, 433), (218, 414))
        q.pane(BONE, (223, 410), (195, 387, 192, 351), (209, 381, 231, 393), w=3)
        q.pane(RED, (256, 326), (219, 354), (214, 369), (256, 389), w=2)
        q.pane(NIGHT, (226, 363), (234, 351), (244, 369), w=2)
    jewel(p, 256, 270, 11, TEAL, ICE, 2.25)
    p.disc(256, 415, 41, None, 16)
    p.disc(256, 415, 37, None, 8, GOLD)
    p.line(3, (229, 400), (213, 435, 258, 447), c=CREAM)
    jewel(p, 256, 527, 20, TEAL, ICE)
    flame(p, 256, 970, 307, 69)
    for q, bowed in zip(p.pair(), [False, True]):
        prisoner(q, bowed)
        chain(q, (106, 425), (63, 606), 7, size=1.2)
        chain(q, (113, 431), (216, 595), 7, size=1.2)
        # Gaoler's clenched fists on the two bights.
        t = q.at(105, 430, -.1)
        t.pane(RUBY, (-54, -12), (-29, -47), (30, -46), (53, -15),
               (46, 29), (-18, 41), (-46, 29), w=6)
        for i in range(4):
            f = t.at(-41+i*23, -13+abs(i-1.5)*7)
            f.pane(RED, (-13, -15), (0, -24), (13, -11), (12, 25),
                   (1, 39), (-12, 22), w=3)
            f.pane(GOLD, (-7, 13), (8, 11), (7, 29), (0, 40), w=2)
            f.line(3, (-7, -10), (3, -15), c=FIRE)
        t.pane(SCARLET, (51, 13), (36, -31), (6, -35), (-8, -13),
               (17, -7), (35, 17), w=4)
    chain(p, (18, 801), (494, 801), 15, 108, 1.64)
    p.disc(256, 905, 37, GOLD, 5)
    p.disc(256, 905, 26, HONEY)
    p.disc(256, 900, 11, LEAD, 0)
    p.pane(LEAD, (256, 896), (266, 921), (246, 921), w=0)
    border(p, BLUE, TEAL)


def firebird(p):
    # Crook-backed herald of the furnace. The large open beak is in profile.
    p.pane(NIGHT, (479, 240), (457, 348, 354, 354, 301, 391), (215, 511),
           (352, 651), (484, 709), w=8)
    p.pane(WINE, (362, 472), (380, 338, 449, 273, 481, 262),
           (449, 330, 446, 391), (490, 351), (469, 492), w=5)
    p.pane(SCARLET, (388, 425), (422, 307, 473, 274), (449, 329), w=3)
    p.pane(RUBY, (409, 485), (449, 416, 481, 387), (452, 506), w=4)
    p.pane(INK, (423, 688), (332, 688, 239, 553, 228, 486), (318, 383),
           (414, 414, 435, 567, 423, 688), w=7)
    for i in range(4):
        q = p.at(251+i*34, 472-i*14, -.15+i*.17)
        q.pane(VIOLET if i%2 else SLATE, (0, 0), (22, -36), (53, -4),
               (82, 80, 76, 122), (56, 54, 0, 0), w=4)
        q.line(2.5, (16, -4), (43, 23), c=SHADE)
    # Back-swept helical horn.
    p.pane(LEAD, (217, 294), (234, 217, 372, 274, 368, 136),
           (422, 207, 360, 310, 295, 332), w=7)
    p.pane(SLATE, (253, 270), (300, 247, 376, 267, 370, 148),
           (405, 234, 343, 270, 276, 288), w=3)
    p.line(4, (368, 159), (370, 235, 318, 245, 268, 258), c=HONEY)
    for a, b, c, d in [(285, 251, 321, 306), (313, 243, 343, 285), (339, 225, 366, 258)]:
        p.gilt((a, b), (c, d), width=4)
    p.pane(NIGHT, (164, 344), (158, 299, 193, 260, 221, 260), (282, 251, 323, 317),
           (395, 282), (361, 338, 327, 360), (325, 425), (242, 462), (172, 454),
           (241, 407), (207, 365), w=7)
    p.pane(RUBY, (169, 329), (171, 282, 218, 266), (275, 259, 306, 310),
           (242, 282, 182, 333), w=3)
    p.pane(RED, (300, 341), (384, 292), (333, 349), (321, 353), w=3)
    p.pane(INK, (322, 369), (301, 426), (208, 464), (263, 414), (238, 391))
    p.pane(VIOLET, (235, 381), (315, 343), (279, 414), (266, 384), w=3)
    p.pane(LEAD, (183, 341), (205, 355), (293, 288), (244, 365), (215, 370))
    p.pane(SCARLET, (193, 346), (274, 309), (240, 360, 214, 366, 193, 346), w=0)
    p.pane(SUN, (201, 347), (261, 317), (240, 353, 218, 365, 201, 347), w=0)
    p.disc(222, 343, 11, CREAM, 0)
    p.line(4, (222, 334), (220, 351))
    p.pane(RED, (163, 332), (289, 286), (195, 341), w=3)
    p.pane(BRONZE, (188, 340), (111, 364, 115, 421, 131, 453),
           (133, 411, 178, 396, 244, 404), w=6)
    p.pane(GOLD, (187, 347), (129, 362, 118, 401, 129, 439), (139, 393, 206, 376), w=3)
    p.pane(LEAD, (167, 369), (190, 359), (182, 369), w=2)
    p.pane(RED, (236, 420), (147, 412, 193, 497, 114, 496),
           (155, 516, 169, 473, 197, 455), w=3)
    for i in range(4):
        x = 163+i*19
        p.pane(CREAM, (x, 402), (x+17, 401), (x+10, 432-i*4), w=2)
    p.pane(OCHRE, (244, 423), (216, 446, 155, 449), (205, 482, 255, 451), w=4)
    p.line(4, (168, 452), (218, 459, 240, 437), c=SUN)
    p.gilt((221, 484), (309, 477, 353, 371), width=10)
    rose(p, 314, 448, 33, RUBY, FIRE)
    # Reaching claw, with the fingertips silhouetted against a single gold pane.
    p.pane(INK, (448, 615), (372, 526), (266, 497), (213, 521), (245, 557),
           (298, 556), (378, 653), w=6)
    p.pane(VIOLET, (417, 589), (364, 532), (263, 502), (315, 535), w=3)
    p.pane(RUBY, (366, 536), (338, 510), (298, 562), (319, 590), w=5)
    p.gilt((302, 565), (338, 514))
    for i in range(3):
        t = p.at(254+i*22, 512+12*i, -.14*i)
        t.pane(SLATE, (15, 3), (-38, -1), (-63, 25), (-55, 44),
               (-35, 23), (5, 21), w=4)
        t.pane(LIGHT, (-62, 22), (-79, 39, -73, 72), (-63, 49, -47, 33), w=3)


def pyre(p, rng):
    field(p, rng, [RUBY, RED, WINE, WINE], HONEY)
    nimbus(p, 239, 364, 186, [SUN, HONEY, CREAM, FIRE], 30)
    for i in range(20):
        x = rng.randrange(47, 460)
        jewel(p, x, rng.randrange(485, 680), rng.randrange(4, 9), SCARLET, SUN, 2.7)
    flame(p, 247, 842, 429, 108, True, True)
    firebird(p)
    flame(p, 84, 846, 407, 75, False, True)
    flame(p, 430, 869, 354, 65, True)
    # The first supplicant looks directly into the open jaws, arms spread.
    p.pane(NIGHT, (89, 985), (32, 758), (51, 635), (88, 622), (96, 710),
           (211, 753), (293, 676), (308, 593), (351, 596), (367, 723),
           (264, 819), (306, 987), w=7)
    for x, y, a, flip in [(72, 641, -.21, False), (329, 610, .52, True)]:
        q = p.at(x, y, a, 1.08, flip)
        reach(q)
        q.pane(SKIN, (-19, 0), (14, 2), (25, 42), (-23, 51), w=3)
        q.pane(BONE, (1, -1), (12, 3), (17, 42), (7, 39), w=0)
        q.gilt((-23, 46), (24, 39), width=6)
    p.pane(VIOLET, (352, 666), (351, 709), (217, 810), (295, 721), w=4)
    p.pane(SLATE, (56, 702), (73, 746), (141, 774), (98, 895), w=3)
    soul(p.at(172, 667, .93, 1.17, True), INK, SHADE)
    p.pane(WINE, (72, 680), (181, 770, 277, 703), (224, 774, 178, 833),
           (103, 786, 72, 680), w=5)
    p.pane(RED, (78, 690), (125, 767, 243, 733), (209, 767), (149, 753),
           (180, 803), (116, 767), w=3)
    p.gilt((83, 692), (166, 754, 268, 709))
    # A second soul bows and covers her brow amid the next rank of flames.
    flame(p, 268, 985, 315, 65, True)
    p.pane(INK, (260, 986), (289, 845), (371, 773), (445, 768, 486, 879), (471, 995), w=6)
    p.pane(VIOLET, (345, 813), (441, 787), (474, 912), (430, 846), (357, 923))
    soul(p.at(357, 748, -.48, 1.05, True), BRONZE, GOLD, False)
    p.pane(SLATE, (301, 842), (381, 841, 429, 785), (404, 878), (322, 903))
    p.gilt((305, 840), (382, 831, 428, 789), width=6)
    reach(p.at(295, 765, .54, .95, True))
    p.pane(SKIN, (281, 769), (309, 762), (330, 849), (284, 864), w=4)
    p.pane(INK, (268, 891), (277, 820), (329, 805), (378, 913), w=5)
    p.gilt((277, 820), (329, 805))
    for x, y, h, b, flip, hot in [
        (65, 1006, 337, 72, True, False), (426, 1036, 376, 65, False, True),
        (177, 1038, 301, 67, False, True), (346, 1041, 242, 70, False, False),
        (98, 1050, 222, 58, True, True), (255, 1078, 256, 83, True, True),
        (391, 1060, 197, 60, True, True),
    ]:
        flame(p, x, y, h, b, flip, hot)
    border(p, RUBY, HONEY)


def glass(image, seed):
    """Rippled cathedral glass, grisaille at seams, seeds and a little halation."""
    rng = np.random.default_rng(seed)
    y, x = np.indices((H, W), dtype=np.float32)

    def cloud(dx, dy=None):
        noise = rng.standard_normal((H//(dy or dx), W//dx), dtype=np.float32)
        return np.asarray(Image.fromarray(noise).resize((W, H), Image.Resampling.BICUBIC))

    # Slightly wander the drawn lines without perturbing the exact outside cut.
    def ripple():
        return (.7*cloud(34) + .32*cloud(9) + .16*cloud(3)) * np.minimum(.03*y, 1)

    u = np.clip(np.rint((x+.5+ripple())*AA).astype(int), 2, W*AA-2)
    v = np.clip(np.rint((y+.5+ripple())*AA).astype(int), 2, H*AA-2)
    pixels = np.asarray(image)
    rgb = np.zeros((H, W, 3), dtype=np.float32)
    for j in range(-2, 2):
        for i in range(-2, 2):
            rgb += pixels[v+j, u+i] / np.float32(16)
    lead = np.clip((44-rgb.max(axis=2))*.05, 0, 1)
    mask = Image.fromarray(np.uint8(lead*255))
    near = np.asarray(mask.filter(ImageFilter.GaussianBlur(1.35))) / np.float32(255)
    far = np.asarray(mask.filter(ImageFilter.GaussianBlur(5))) / np.float32(255)
    grain = cloud(1)
    swirls = cloud(10, 26)+.65*cloud(4, 9)+.4*cloud(2)
    ripple_light = np.sin(swirls*2.1 + cloud(28)*3.3 + x*.28 - y*.12)
    ripple_light = np.maximum(ripple_light, 0)**5
    density = .10*cloud(34)+.078*swirls+.05*grain+.11*ripple_light
    # A dark stain pools just inside the came. Interrupted highlights catch its lip.
    brightness = 1.21 + density - .54*near - .42*far
    brightness -= .14*((x-256)/256)**2
    rgb *= brightness[..., None]
    bevel = (np.roll(near, 1, axis=0)-np.roll(near, -1, axis=0))
    rgb += (bevel*(30+grain*10)+np.maximum(0, grain-1.75)**2*15)[..., None]
    rgb += (swirls*6+cloud(12)*6)[..., None]*np.array([.1, .56, 1], np.float32)
    # Backscatter from the brightest flashed panes only.
    glow = Image.fromarray(np.uint8(np.clip(rgb-112, 0, 255)))
    for radius, amount in ((3, .19), (13, .15)):
        rgb += np.asarray(glow.filter(ImageFilter.GaussianBlur(radius))) * np.float32(amount)
    # Roll off highlights so the pale panes retain the texture of the glass.
    high = np.maximum(rgb-210, 0)
    rgb -= high*high/(high+58)
    inset = R-np.sqrt(R**2-np.maximum(0, SPRING-y-.5)**2)
    rgb[np.minimum(x+.5, W-x-.5) < inset] = [6, 4, 9]
    return Image.fromarray(np.uint8(np.clip(rgb, 0, 255)))


def render(scene, seed):
    image = Image.new('RGB', (W*AA, H*AA), LEAD)
    scene(Cartoon(image), random.Random(seed))
    png = PngImagePlugin.PngInfo()
    png.add(b'sRGB', b'\x00')
    DEST.mkdir(parents=True, exist_ok=True)
    glass(image, seed).save(DEST / f'{scene.__name__}.png', pnginfo=png)


if __name__ == '__main__':
    render(throne, 7481)
    render(chains, 7482)
    render(pyre, 7483)
