"""Blender --background --python-exit-code 1 --python tools/arena_black_sanctuary.py

The whole walk surface and its ward are world-scale. The remaining meshes are
local masters. Each placement uses a ground pivot, metres, and a turn about up;
like Arena.marker, the placement table is converted to Godot axes on export.
"""
from collections import defaultdict
from math import cos, sin, pi, tau, sqrt
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, Surface, boundary_loops, godot, inside, planar_union
from mathutils import Vector


# Plan view: +Y north. Keep the two lower points free on either side of the
# entrance; bridges leave from the other three, not the valleys of the star.
def plan(arena):
    star = []
    for i in range(10):
        r = 25 if i % 2 == 0 else 11.6
        star.append((r * sin(i * pi / 5), r * cos(i * pi / 5)))
    islands = [star,
        [(-4.6, 0), (-4.6, -39), (-10.5, -45), (-10.5, -54), (-7, -57),
         (7, -57), (10.5, -54), (10.5, -45), (4.6, -39), (4.6, 0)],
        [(-4, 10), (-4, 29), (-12, 34), (-12, 45), (-7, 51), (7, 51),
         (12, 45), (12, 34), (4, 29), (4, 10)],
        # The bridges taper into the arms rather than filling the two
        # upper notches of the pentagram with a single rectangular strip.
        *[[(side*x, y) for x, y in [(13, 1), (22, 3.6), (33, 3.6), (33, 11.6),
                                     (22, 11.6), (17, 8), (13, 8)]] for side in (-1, 1)],
        # West: the chain choir, a chamfered octagon.
        [(-50, 3), (-43, -4), (-34, -4), (-28, 2), (-28, 13), (-34, 19),
         (-43, 19), (-50, 12)],
        # East: stepped furnace transept with paired side apses.
        [(28, 0), (35, 0), (35, -6), (44, -6), (44, 0), (51, 0),
         (51, 15), (44, 15), (44, 21), (35, 21), (35, 15), (28, 15)]]
    deck = planar_union(islands, lambda p: any(inside(p, loop) for loop in islands))
    arena.mesh('FloorPentagram', deck, floor=True)
    loop, = boundary_loops(deck)
    # A continuous inward-facing ward above the gilded coping stops jumps
    # and knockback. No collision or navigation at all on the sea beneath.
    guard, rock, trim = Surface(), Surface(), Surface()
    profiles = []
    for i, p in enumerate(loop):
        u = (Vector(p) - Vector(loop[i - 1])).normalized()
        v = (Vector(loop[(i + 1) % len(loop)]) - Vector(p)).normalized()
        t = (u + v).normalized()
        out = Vector((t.y, -t.x, 0)) / max(0.4, t.dot(v))
        if i % 5 == 0:
            contact = (Vector(p) + Vector(loop[(i + 1) % len(loop)])) * .5
            arena.boundary.append(contact)
            arena.dressing.append(contact + Vector((v.y*.5, -v.x*.5, 8)))
        # Raise the outer parapet under the choir windows; along the
        # bridges leave the coping low so the magma remains in sight.
        wall = max(0, min(.94, (max(abs(p[0]), p[1]) - 29) * .27))
        profiles.append([Vector(p) + out * width + Vector((0, 0, z)) for width, z in
                         [(0, -0.15), (0, 8), (0, 0), (0, wall+.19), (0.1, wall+.26),
                          (0.45, wall+.26), (0.56, wall+.13), (0.56, -0.32), (0.34, -0.44),
                          (0.34, -0.54), (0.22, -0.6), (0.22, -1.65), (-0.4, -2.45)]])
    for a, b in zip(profiles, profiles[1:] + profiles[:1]):
        guard.quad(a[0], a[1], b[1], b[0])
        for j in range(2, len(a) - 1):
            (trim if j in (3, 5, 8) else rock).quad(a[j], a[j + 1], b[j + 1], b[j])
    arena.mesh('BoundaryWard', guard)
    arena.mesh('Skirt', rock)
    arena.mesh('Coping', trim)
    for label, point in {'Entry': (0, -48, 0), 'Safe': (0, -6, 0), 'Reward': (0, 0, 0),
                         'Gate0': (-6, 39, 0), 'Gate1': (0, 39, 0), 'Gate2': (6, 39, 0)}.items():
        arena.marker(label, point)
    arena.nav = [(0, -32, 0), (0, -14, 0), (0, 0, 0), (0, 24, 0), (0, 43, 0),
                 (-24, 7.6, 0), (-39, 7.6, 0), (24, 7.6, 0), (39, 7.6, 0),
                 (39, -2, 0), (39, 17, 0), (-11, -14, 0), (11, -14, 0)]


# Build each casting in sections, sharing the library's metric UVs. Arches,
# masks and crockets face south (-Y in Blender, +Z in the game).
def sweep(mesh, rings):
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            mesh.quad(a[i - 1], a[i], b[i], b[i - 1])
    for i in range(1, n - 1):
        mesh.triangle(rings[0][0], rings[0][i + 1], rings[0][i])
        mesh.triangle(rings[-1][0], rings[-1][i], rings[-1][i + 1])


def turned(mesh, x, y, profile, n=8):
    angles = [tau * (j + .5) / n for j in range(n)]
    sweep(mesh, [[(x + r * cos(t), y + r * sin(t), z) for t in angles] for z, r in profile])


def pier(stone, gilt, x, y, h, r):
    turned(stone, x, y, [(-2.3, r*.55), (-1, r*1.22), (.4, r*1.22), (.6, r),
                         (.86, r), (1, r*.83), (h-.9, r*.72), (h-.52, r),
                         (h-.24, r), (h, r*1.26), (h+.22, r*1.26), (h+.37, r),
                         (h+1.2, r*.86), (h+1.45, r*.58), (h*1.4, .055)])
    for z, w in [(.41, 1.26), (.9, 1.04), (h-.45, 1.04), (h+.16, 1.32), (h+1.18, .92)]:
        turned(gilt, x, y, [(z, w*r), (z+.09, w*r), (z+.16, w*r*.83)])
    for j in range(4):
        u, v = x + r*.87*cos(j*pi/2), y + r*.87*sin(j*pi/2)
        turned(stone, u, v, [(.55, r*.28), (h, r*.21), (h+.7, r*.23), (h+2, .03)], 6)
        turned(gilt, u, v, [(h+.6, r*.26), (h+.76, r*.26), (h+1.02, .035)], 6)


def lancet(kit, window):
    # The glass rises 0.68 pane widths from springing to apex. Carry that
    # same circular profile through the stone, recessed gold and hood mould.
    spring = 11.56 if window else 6.2
    s, g = kit['Stone'], kit['Gold']
    radius = (5.44**2 + 4**2) / 8
    for side in (-1, 1):
        pier(s, g, side * 4.9, 0, spring + 1.7, .92)
        def course(fabric, start, end, near, far, depth, front):
            rings = []
            # A window jamb and its arch share the springing ring. Separate
            # capped sweeps would leave coincident faces inside the trim.
            steps = 12 if end - start >= 1 else 2
            path = ([0] if start == 0 else [])
            start = max(start, 1)
            path.extend(start + (end - start) * i / steps for i in range(steps + 1))
            for t in path:
                z = 1 + (spring - 1) * t if t < 1 else spring + 5.44 * (t-1)
                x = sqrt(radius**2 - max(0, z - spring)**2) + 4 - radius
                rings.append([(side * (x + dx), y, z + dx * max(0, t - 1))
                              for dx, y in [(near, front), (near, depth), (far, depth), (far, front)]][::-side])
            sweep(fabric, rings)
        course(s, 0 if window else 1, 2, -.035, 1.18, .68, -.65)
        course(g, 0 if window else 1, 2, -.06, .06, -.57, -.75)
        course(g, 1, 2, .88, 1, -.63, -.76)
        for i in range(9):
            course(s, 1 + i/9, 1 + (i+.95)/9, .14, .8, -.63, -.83)
        if window:
            # Coursed spandrels behind the hood mould. Cover the opaque
            # pane's upper corners with masonry, not a rectangle of lead.
            for i in range(9):
                rings = []
                for dz in (i*.61, (i+1)*.61-.018):
                    x = sqrt(radius**2 - dz**2) + 4.10 - radius
                    rings.append([(side*u, y, spring+dz) for u, y in
                                  [(x,-.32), (4.95,-.32), (4.95,.55), (x,.55)]][::side])
                sweep(s, rings)
        for i in range(1, 6):
            z = spring + i * .91
            x = sqrt(radius**2 - (z-spring)**2) + 5 - radius
            turned(g, side*x, 0, [(z+.34, .26), (z+1.04, .23), (z+1.91, .04)], 5)
    crown = spring + 5.44
    turned(s, 0, 0, [(crown-.48, .27), (crown+.1, .95), (crown+1.33, .88), (crown+3.55, .045)])
    turned(g, 0, 0, [(crown+.83, .96), (crown+1.06, .96), (crown+1.42, .64)])
    if window:
        sweep(s, [[(-5, -.8, z), (5, -.8, z), (5, .8, z), (-5, .8, z)] for z in (-1.8, 1.1)])


def skull(kit):
    # Cheekbones, jaw, teeth, triangular nasal cavity and deep slanted sockets
    # on a tapering cranium. Faceted horns sweep out and back over the brow.
    bone, black, gilt = kit['Bone'], kit['Socket'], kit['Gold']
    sweep(bone, [[(w*cos(t), d*sin(t), z) for t in (i*tau/12 for i in range(12))]
                 for z, w, d in [(-.75,.38,.54), (-.46,.46,.65), (-.29,.75,.66),
                                  (.05,.68,.64), (.37,.79,.66), (.78,.58,.5), (.92,.24,.24)]])
    for side in (-1, 1):
        for i in range(3):
            turned(bone, side * (.06 + .123*i), -.5 + .035*i, [(-.94+.04*i,.06), (-.59,.088)], 5)
        for material, outline, depth in [
                (black, [(.09,.13), (.6,.27), (.52,-.11), (.21,-.22)], .76),
                (bone, [(.04,.2), (.6,.38), (.74,.32), (.1,.09)], .81),
                (gilt, [(.19,.035), (.51,.14), (.38,.014), (.22,-.015)], .79)]:
            sweep(material, [[(x*side, -y, z) for x,z in outline[::side]] for y in (depth,.36)])
        sweep(gilt, [[(side*x + r*.8*cos(t)*u, -.04 + r*sin(t), z - side*r*.8*cos(t)*v)
                      for t in (i*tau/8 for i in range(8))]
                     for x,z,r,u,v in [(.45,.28,.38,.4,1), (.91,.55,.31,.6,.8),
                                        (1.15,1,.22,1,.4), (1.08,1.38,.13,1,-.2), (.87,1.87,.024,1,-.6)]])
    sweep(black, [[(-.15,y,-.52), (0,y,-.17), (.15,y,-.52)] for y in (-.74,-.49)])


def castings(arena):
    parts = defaultdict(lambda: defaultdict(Surface))
    lancet(parts['Arch'], False)
    lancet(parts['Window'], True)
    pier(parts['Pillar']['Stone'], parts['Pillar']['Gold'], 0, 0, 6.4, .92)
    skull(parts['Skull'])
    pot = parts['Brazier']
    turned(pot['Stone'], 0, 0, [(-2,.23), (-.8,.7), (.14,.71), (.29,.52),
                               (.38,.56), (.58,.36), (1,.29), (1.19,.46), (1.64,.83)], 10)
    turned(pot['Gold'], 0, 0, [(1,.37), (1.12,.54), (1.41,.71), (1.56,.86), (1.69,.84)], 10)
    turned(pot['Coals'], 0, 0, [(1.68,.76), (1.76,.68), (1.81,.42)], 10)
    for i in range(10):
        a = i * tau/10
        turned(pot['Stone'], .78*cos(a), .78*sin(a), [(1.49,.09),(1.69,.14),(2.06,.025)], 5)
    # Six-metre runs of wrought links for the western choir.
    for j in range(18):
        rings = []
        for i in range(13):
            a = tau * i/12
            ring = []
            for k in range(5):
                b = tau*k/5
                u, v = (.17+.043*cos(b))*sin(a), .043*sin(b)
                ring.append((v if j % 2 else u, u if j % 2 else v, j*.33 + (.25+.043*cos(b))*cos(a)))
            rings.append(ring)
        for a, b in zip(rings, rings[1:]):
            for i in range(5):
                parts['Chain']['Gold'].quad(a[i-1], a[i], b[i], b[i-1])
    # Shattered hexagonal basalt columns beyond the floor. Lean and fracture
    # their crowns independently; the horizon should not look like a fence.
    for i in range(9):
        a, r = i*tau/9, arena.rng.uniform(.45,1.55)
        h = arena.rng.uniform(2,10) if i else 13
        x, y = (2*cos(a), 2*sin(a)) if i else (0,0)
        sweep(parts['Crag']['Stone'], [[(x+r*w*cos(t)+z*.13, y+r*w*sin(t), z+w*sin(t))
              for t in (k*tau/6 for k in range(6))] for z,w in [(-5,1.3),(h*.7,1),(h,.48)]])
    for name, surfaces in parts.items():
        for mat, mesh in surfaces.items():
            arena.mesh(name + '_' + mat, mesh)


def install(arena):
    posts = defaultdict(list)
    def place(name, x, y, z=0, turn=0, scale=1):
        posts[name].append(godot((x, y, z)) + [round(turn, 6), round(scale, 6)])

    def pillar(x, y, turn, scale=1):
        place('Pillar', x, y, 0, turn, scale)
        for height, size in [(2.2, .67), (4.44, .8)]:
            place('Skull', x+sin(turn)*.96*scale, y-cos(turn)*.96*scale, height*scale, turn, size*scale)

    def passage(x, y, turn, scale):
        place('Arch', x, y, 0, turn, scale)
        for side in (-1, 1):
            for facing in (turn, turn + pi):
                place('Skull', x + (side*4.9*cos(turn)+sin(facing))*scale,
                      y + (side*4.9*sin(turn)-cos(facing))*scale, 3*scale, facing, .88*scale)
        for facing in (turn, turn + pi):
            place('Skull', x+sin(facing)*scale, y-cos(facing)*scale, 11.97*scale, facing, 1.16*scale)

    def light(x, y, theme, turn, size):
        place('Window', x, y, 0, turn, size)
        place(theme, x, y, 9*size, turn, size)

    passage(0, -36, 0, 1.2)
    passage(0, -17, 0, 1.2)
    passage(0, 25, 0, 1.07)
    light(0, 52, 'Throne', 0, 1.42)
    for side in (-1, 1):
        inward = -side*pi/2
        passage(24*side, 7.6, inward, 1.06)
        # Choir stalls below the central lancet and galleries running north.
        light(11.4*side, 49.6, 'Pyre' if side > 0 else 'Chains', inward*.58, .78)
        light(13.1*side, 39, 'Throne', inward, .73)
        # Windows on the outside of the entrance terrace. The space between
        # the two crossing arches is open to the sea, not another hall.
        light(11.5*side, -49.5, 'Pyre' if side > 0 else 'Chains', inward, .82)
        pillar(5.68*side, -25, inward, .87)
        pillar(15.35*side, -21.4, -side*.84, 1.2)
        pillar(7.55*side, 30.1, -side*.35, 1.36)
        for x,y,size in [(8.9,-42.3,1), (5.22,-32,.85), (5.22,-21,.85), (5.4,-15.6,1),
                         (4.7,20,.85), (10.4,31.6,1.4), (6.9,51.5,1.2),
                         (20,2.25,.94), (20,10.9,.94)]:
            place('Brazier', side*x, y, scale=size)
    light(-51, 7.5, 'Chains', pi/2, .99)
    for side in (-1, 1):
        light(-47.5, 7.5+side*9, 'Chains', pi/2-side*.77, .73)
        place('Arch', -38.5, 7.5+side*12.7, scale=1.09)
        for j in (-1, 0, 1):
            place('Chain', -38.5+2.6*j, 7.5+side*12.7, 3-2*abs(j), scale=1.66-.16*abs(j))
        place('Brazier', -47.4, 7.5+side*7.9, scale=1.12)
    light(52, 7.5, 'Pyre', -pi/2, 1.2)
    for side in (-1, 1):
        light(39.5, 7.5+side*14.6, 'Pyre', 0 if side > 0 else pi, .8)
        for x in (33.4, 45.6):
            place('Brazier', x, 7.5+side*9, scale=1.8)
        pillar(51.6, 7.5+side*8, -pi/2, 1.5)
    for i in range(64):
        t = tau*i/64
        r = arena.rng.uniform(65,101)
        place('Crag', r*sin(t), r*cos(t), -4, t, arena.rng.uniform(.62,2.95))
    return posts


if __name__ == '__main__':
    arena = Arena('black_sanctuary', 71006)
    plan(arena)
    castings(arena)
    arena.finish({'footprint': 'South causeway, pentagram, west choir, north throne and east furnace',
                  'placements': install(arena), 'stations': [[0,0,0], [-39,0,-7.6], [0,0,-40], [39,0,-7.6]]},
                 sources=[Path(__file__).with_name('arena_mesh.py'), Path(__file__)], cave_variant=False)
