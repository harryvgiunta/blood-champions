"""Blender castings for the seven abstract reward marks, not planar silhouettes."""
from math import cos, sin, pi, tau

from portal_metalwork import GOLD, SILVER, STEEL, GEM


def petal(s, outline, project, levels, bands):
    """A convex crown raised in narrowing courses above an undercut foot."""
    rings = [[(*project(x * k, y * k), depth) for x, y in outline] for k, depth in levels]
    s.loft(rings, bands[-1], bands)


def heart_outline():
    half = []
    for i in range(22):
        t = pi * i / 22
        half.append((48 * sin(t) ** 3, 3 * (13*cos(t) - 5*cos(2*t) - 2*cos(3*t) - cos(4*t))))
    return half + [(0, -51)] + [(-x, y) for x, y in reversed(half[1:])]


def health(s):
    # Repoussé heart. The cross rises from a blued channel, edged in gold.
    petal(s, heart_outline(), lambda x, y: (x, y),
          [(.91, -11), (1, -6), (1, 0), (.93, 4), (.86, 4), (.82, 3), (.77, 6), (.57, 9), (.36, 10)],
          [GOLD, STEEL, GOLD, GOLD, STEEL, GOLD, SILVER, SILVER])
    for w, h, back, front, metal in [(8, 20, 6, 11, STEEL), (6.1, 18, 10, 14, GOLD), (4, 15, 13, 15, GEM)]:
        path = [(-w,h),(w,h),(w,w),(h,w),(h,-w),(w,-w),(w,-h),(-w,-h),(-w,-w),(-h,-w),(-h,w),(-w,w)]
        s.plate([(x, y - 7) for x, y in path], metal, back, front, .75)
    for sign in [-1, 1]:
        s.jewel(sign * 24, 20, 5.7, 4.2, 5)
    s.jewel(0, -36, 5.5, 3, 5)


def stamina(s):
    # A folded, double-edged bolt, with a separate ridge on each change of direction.
    outline = [(3, 49), (33, 49), (9, 11), (35, 14), (-20, -53), (-9, -11), (-37, -15)]
    s.plate(outline, STEEL, -9, 2, 2.5, GOLD)
    s.plate([(x*.985, y*.985) for x, y in outline], GOLD, 1, 5, 1.45)
    upper = [(5, 45), (26, 45), (0, 6), (-30, -10)]
    lower = [(-30, -10), (0, 6), (25, 9), (-13, -40), (-4, -7)]
    s.cut(upper, SILVER, 4, 6, (-1, 19, 15))
    s.cut(lower, SILVER, 4, 6, (2, -3, 13))
    s.jewel(-3, 1, 10, 5.7, 7.2)
    for x, y in [(-32, 27), (32, -20)]:
        s.cut([(x-5, y), (x+3, y+9), (x+5, y), (x-3, y-9)], GEM, -3, 1, (x, y, 6))


def blade(s, path, metal):
    """Taper, twist and fuller of a single swept quill or talon. Each sample
    gives the centre, half-width and height of the dorsal ridge.
    """
    sections = []
    for i, (x, y, d, w, h) in enumerate(path):
        a, b = path[max(i-1, 0)], path[min(i+1, len(path)-1)]
        u, v = b[0] - a[0], b[1] - a[1]
        k = w / (u*u + v*v)**.5
        sections.append([(x - v*k*r, y + u*k*r, d + h*z) for r, z in
                         [(-1, 0), (-.76, .36), (.12, 1), (.65, .51), (1, 0), (.61, -.61), (-.42, -.78)]])
    s.loft(sections, metal)
    s.tube([row[2] for row in sections], GOLD, [min(1.32, row[3]*.13) for row in path], 6)


def speed(s):
    # A swept wing. Each overlapping flight feather sweeps up and away
    # from the gold shoulder, so the wing still reads in strong foreshortening.
    for i in range(5):
        x, y = -53 + 10*i, 44 - 17*i
        d = -6 + 2*i
        blade(s, [(32-i*2, -5-i*4, d, 4.3, 3), (16-2*i, 9-9*i, d+2, 9.3, 6),
                  (-7+i*3, 20-13*i, d+3, 9, 6), (x+12, y-9, d+3, 5, 4),
                  (x, y, d+2, .38, .46)], SILVER)
    s.tube([(-28, 29, 1), (-9, 31, 2), (10, 29, 3), (27, 20, 3), (40, 7, 2), (45, -9, 0)],
           GOLD, [1, 3.6, 5.5, 6.4, 5, 2.5])
    s.cut([(7,-14), (16,10), (32,13), (49,-11), (34,-6), (22,-36)], GOLD, -7, 3, (25, -5, 12))
    s.jewel(25, -5, 8, 10, 14)


def luck(s):
    s.tube([(0, 0, -4), (9, -14, -4), (19, -28, -3), (31, -37, -2), (43, -42, 0)],
           GOLD, [4, 4, 3.8, 2.4, .6])
    for i in range(4):
        a = i * pi/2 - .1

        def leaf(x, y):
            y += 28
            return x*cos(a) - y*sin(a), x*sin(a) + y*cos(a)

        edge = [(x*.425, y*.43) for x, y in heart_outline()]
        petal(s, edge, leaf, [(.89, -7), (1, -3), (1, 1), (.88, 4), (.79, 3.5), (.6, 7), (.27, 10)],
              [STEEL, GOLD, GOLD, STEEL, SILVER, SILVER])
        s.tube([(*leaf(0, y), z) for y,z in [(-20,4),(-13,7),(-5,10),(1,11),(5,9)]],
               GOLD, [1.4,1.5,1.2,1,.3], 6)
    s.ring(0, 0, 5, 9, 2)
    s.jewel(0, 0, 4, 9, 9)


def critical(s):
    # A broken sight with four mitred pointers. Concentric wires catch
    # thin glints against the wide silver band, even low on the screen.
    s.ring(0, 0, -2, 32.5, 7.7, SILVER, 48)
    for r in (25.6, 38.8):
        s.ring(0, 0, 1, r, 2.2, GOLD, 48)
    for i in range(4):
        a = i * pi/2
        p = [(x*cos(a)-y*sin(a), x*sin(a)+y*cos(a))
             for x,y in [(0,52),(8,40),(6,30),(0,15),(-6,30),(-8,40)]]
        s.plate(p, STEEL, -5, 6, 1.2)
        s.cut(p, GOLD, 5, 7, (-34*sin(a),34*cos(a),15))
        s.jewel(23*cos(a) - 23*sin(a), 23*sin(a) + 23*cos(a), 5, 3.2, 3.2)
    s.jewel(0, 0, -4, 14, 14, GEM, 4)


def ability(s):
    s.ring(0, 0, -5, 27, 1.8, GOLD)
    for i in range(8):
        a = i*pi/4
        r, w = (42,5.2) if i%2 else (52,10)
        d = -6 if i%2 else 2
        points = [(x*cos(a)-y*sin(a), x*sin(a)+y*cos(a))
                  for x, y in [(0,r), (w,18), (0,4), (-w,18)]]
        s.cut(points, GOLD if i%2 else SILVER, d-5, d+2, (-21*sin(a), 21*cos(a), d+11))
    s.jewel(0, 0, 3, 17, 21)
    for side in (-1, 1):
        s.jewel(side*15, 0, 7, 3.8, 5.8, SILVER, 4)


def attack(s):
    for i in range(3):
        x, y, d = 16*(i-1), -14*(i-1), 6 if i == 1 else -2
        k = 1 if i == 1 else .77
        def point(a,b,z,w,h):
            return x + a*k, y + b*k, d+z, w*k, h*k
        blade(s, [point(33, 46, -3, .7, 1), point(25, 35, 1, 7.5, 6),
                  point(7, 20, 3, 11, 9), point(-11, 0, 1, 9.2, 8),
                  point(-26, -22, 0, 6.2, 5), point(-37, -47, -2, .4, .5)], SILVER)
        s.jewel(x+7*k, y+20*k, d+9, 4.4*k, 6*k, GEM, 4)


RECIPES = {"health": health, "stamina": stamina, "speed": speed, "luck": luck,
           "critical": critical, "ability": ability, "attack": attack}
