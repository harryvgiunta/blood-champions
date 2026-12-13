"""Pattern cuts for the fitted Watchers, after the mask splice.

Work in the bind, in Ranger metres (+Z up, -Y front). The fit is far from a
uniform scale: e.g. the warden's mantle spans 93 cm, the hips pitch the two
belts up at the back, and the stalker's hide shows through the sternum.
Don't apply a second fit or move the skeleton. Keep the forest pieces as the
pattern blocks, including the two sides and returns of the torn cloth, the UV
islands on the tines and the skinning of each individual layer.
"""

from __future__ import annotations

from collections import defaultdict

import bmesh
import numpy as np
from numpy import cos, sin


WARDEN = 'hollow_warden'
STALKER = 'ossuary_stalker'
ROOT = 'gallowsroot'


def _ease(a, b, x):
    t = np.clip((x - a) / (b - a), 0., 1.)
    return t*t*(3. - 2.*t)


def _bell(x, width):
    return np.exp(-(x / width)**2)


def _unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1.e-12)


def _welt(d, width):
    # A high lip against a narrow shadow cut, not a round cord.
    return _bell(d, width) - .67*_bell(d - width*1.35, width*.74)


def _pleats(a, fall, phase):
    # Some gores hang wide and others double back into the next one. Drift
    # the valleys down the bias; keep the high ridges quieter than the cuts.
    q = a + .093*sin(3*a + phase) + .052*sin(2*a - fall*2.8) + .14*fall
    roll = cos(7*q + phase)
    return .54*roll - .52*_bell(1.+roll, .42) + .29*sin(4*q + 2.1)


def _skirt(p, species):
    """One continuous map through the lining, lip and outer cloth."""
    x, y, z = p.T
    if species == WARDEN:
        # Pull the tent in hard under the stole. Gather it over the leading
        # shin and let the deep folds trail off the other hip into the train.
        fall = _ease(1.24, .21, z)
        v = y - .060*fall
        a = np.arctan2(x, -v)
        front = _ease(.1, .9, cos(a))
        hem = _ease(.72, .16, z)
        tuck = _bell(a + .38 - .26*fall, .34)
        fullness = .050 + .065*fall
        r = 1. + fullness*_pleats(a, fall, .8) - .085*tuck
        r += .064*_welt(sin(a - .44 + .35*fall), .104)*front
        r += .048*_welt(z - 1.062 - .24*x + .065*cos(a), .052)*(1.-fall)
        width = .94 - .24*fall - .055*_bell(z - 1.05, .14)
        depth = .87 - .29*fall + .105*fall*_ease(.0, .25, v)
        lift = .023 + .10*front + .115*tuck + .031*sin(3*a + .2) + .019*sin(6*a)
        return np.column_stack((x*width*r + .021*hem,
                                v*depth*r + .095*fall + .027*hem*sin(2*a),
                                z + hem*np.maximum(.005, lift)))

    if species == STALKER:
        # Short slung apron: the cloth caught up on the right thigh falls
        # into a much longer rag on the left. Leave the fan weights in place.
        fall = _ease(1.11, .75, z)
        v = y - .045
        a = np.arctan2(x, -v)
        r = 1. + (.022 + .080*fall)*_pleats(a, fall, 2.2)
        r += .058*_welt(a - .30 + .32*fall, .15)*_ease(1.14, .94, z)
        lift = .085*sin(a - .82) - .093*_bell(a + .48, .33) + .024*sin(4*a)
        return np.column_stack((x*r*(.89 + .085*fall),
                                .027 + v*r*(.68 + .074*fall) + .018*fall,
                                z + fall*lift - .11*v*(1.-fall)))

    # Weighty coat rather than a pipe under the cape. Squared upper chest,
    # high pinch behind the girdle, then an off-centre fly with the skirt
    # breaking away from it. The buried top cap gets no polar displacement.
    fall = _ease(.97, .43, z)
    waist = _bell(z - .963, .215)
    v = y - .035 - .024*fall
    a = np.arctan2(x, -v)
    front = _ease(.20, .93, cos(a))
    fly = a + .14 - .29*fall + .06*sin(10*z)
    r = 1. + (.035 + .082*fall)*_pleats(a, fall, 4.1)
    r += front*(.084*_welt(fly, .112) - .072*fall*_bell(fly + .16, .12))
    r += .057*_welt(z - 1.086 + .27*x + .043*cos(a), .042)
    r += .052*_welt(z - .806 - .17*x - .074*cos(a), .048)
    lift = .107*front + .078*_bell(fly + .17, .32) - .054*sin(a + 1.8) + .026*sin(3*a)
    return np.column_stack((x*r*(1.01 - .205*waist - .088*fall),
                            .022 + .045*fall + v*r*(.85 - .15*waist - .12*fall),
                            z + fall*lift - .12*v*waist))


def _mantle(p, species):
    x, y, z = p.T
    a = np.arctan2(x, -y)
    front = _ease(.06, .95, cos(a))
    if species == WARDEN:
        # A butchered church stole. A deep point below one side of the face,
        # short over the raised sleeve, broad transverse folds from the pin.
        fall = _ease(1.57, 1.17, z)
        pin = a + .48 - .24*fall
        swag = z - 1.305 - .28*x - .085*_bell(pin, .90)
        r = 1. + .104*_pleats(a, fall, 3.4) + .091*_welt(swag, .042)
        r += front*(.103*_welt(pin, .13) + .072*_welt(pin - .34, .14))
        drop = .176*_bell(pin, .53) + .047*cos(a) - .046*sin(3*a + .8)
        return np.column_stack((x*r*(1.01 - .28*fall),
                                y*r*(.94 - .164*fall) - .026*front*fall,
                                z - fall*drop))
    if species == ROOT:
        # The hide is hitched clear of the bark bib, the back hangs in
        # heavy scallops. Carry more thickness high over one shoulder.
        fall = _ease(1.555, 1.26, z)
        r = 1. + .068*_pleats(a, fall, 1.6) + .059*_welt(z - 1.395 + .18*x, .049)
        r += .066*fall*_welt(a - .79, .16)
        drop = .066*sin(a - .54) + .104*_ease(.0, .18, y) - .078*front
        return np.column_stack((x*r*(1.09 - .205*fall), y*r*(.96 - .175*front),
                                z + .038*_bell(x + .24, .11) - fall*drop))
    # The stalker's cravat bunches on one side and tucks under a strap.
    fall = _ease(1.594, 1.46, z)
    r = 1.04 + .16*fall + .07*sin(5*a - fall) + .097*_welt(z + .27*x - 1.533, .024)
    return np.column_stack((x*r, y*r - .018*front*fall,
                            z - fall*(.068*_bell(a - .35, .66) + .026*sin(2*a))))


def _girdle(p, species):
    x, y, z = p.T
    root = species == ROOT
    v = y - (.04 if root else 0.)
    a = np.arctan2(x, -v)
    # Take the pelvic pitch out of the cuff before setting its cant. Lip
    # and scalloped grain run along the slant, not horizontally in world Z.
    h = z - .29*v - (.946 if root else 1.074)
    r = 1. + .028*_bell(abs(h) - .040, .012) + .013*sin(5*a + 9*h)
    return np.column_stack((x*r*(.89 if root else .90),
                            v*r*(.765 if root else .79) + (.022 if root else .017),
                            (1.001 if root else 1.101) + .88*h + (.17 if root else -.19)*x
                            + .009*sin(2*a)))


def _tunic(p):
    x, y, z = p.T
    # Cover the exposed under-hide at the sternum. Let folds pool above the
    # belt, pull them taut at the X of the harness, pinch in the back seam.
    front = _ease(.01, -.075, y)
    back = _ease(.02, .08, y)
    chest = _bell(z - 1.331, .095)*_bell(x, .145)
    roll = z - 1.175 - .18*x - 1.36*x*x
    tension = z - 1.39 + .47*x + .041*sin(11*x)
    cloth = .011*_welt(roll, .022) + .008*_welt(roll - .064, .025)
    cloth += .008*_welt(tension, .028) + .007*_welt(z - 1.41 - .71*x, .031)
    cloth += .005*_welt(x + .023 + .026*sin(9*z), .015)*back
    return np.column_stack((x*(1. - .072*_bell(z - 1.13, .076)),
                            y - front*(.039*chest + .006 + cloth) + back*(.014 + cloth),
                            z + .008*sin(17*x + 4*z)*_bell(z - 1.23, .12)))


def _limb(p, species, part):
    # Centre lines of the *fitted* tube rings. Keep the elbow/knee and wrist
    # openings on their original axes. Work around each limb, not the torso.
    x, y, z = p.T
    side = np.sign(x.mean())
    if part == 'breeches':
        top, foot, x0, x1, y0, y1 = 1.073, .612, .083, .085, .032, .039
    elif part == 'puttee':
        top, foot, x0, x1, y0, y1 = .622, .128, .084, .083, .044, .071
    elif part == 'bracer':
        if species == ROOT:
            top, foot, x0, x1, y0, y1 = 1.213, .981, .285, .316, -.053, -.067
        else:
            top, foot, x0, x1, y0, y1 = 1.228, 1.011, .274, .303, -.054, -.072
    elif species == WARDEN:
        top, foot, x0, x1, y0, y1 = 1.50, .89, .20, .33, -.041, -.096
    elif species == STALKER:
        top, foot, x0, x1, y0, y1 = 1.49, 1.23, .22, .274, -.046, -.054
    else:
        top, foot, x0, x1, y0, y1 = 1.48, 1.212, .215, .285, -.037, -.053
    t = np.clip((top - z) / (top - foot), 0., 1.)
    u = side*x - (x0 + t*(x1-x0))
    v = y - (y0 + t*(y1-y0))
    a = np.arctan2(u, -v)
    drop = 0.
    if part in ('bracer', 'puttee'):
        # Overlapping hide turns with an oblique lip, wide bound edge and
        # crushed-in wrist. The longer gaiters have a distinct calf bulge.
        band = t + .079*sin(a + side) + .031*cos(2*a - t)
        relief = .115*_welt(band - .35, .066) + .106*_welt(band - .68, .065)
        relief += .105*_bell(t - .11, .07) + .077*_bell(t - .89, .06)
        relief += .068*_welt(a - 1.33 - .31*t, .20)
        relief += (.27 if part == 'puttee' else .135)*_bell(t - .31, .22)
        relief *= _ease(0., .105, t)*_ease(1., .87, t)
    else:
        cuff = _ease(.52, .98, t)
        pinch = t + .119*sin(a + .64*side) + .046*sin(2*a)
        relief = .095*sin(4*a + .7*side - 1.6*t) + .062*cos(3*a + t)
        relief += .133*_welt(pinch - .40, .096) + .118*_welt(pinch - .71, .087)
        relief += .092*_welt(a - 1.2 + .6*t, .235)
        relief += .105*_bell(t - .54, .29) - .087*_bell(t - .77, .11)
        relief *= _ease(.0, .23, t)
        # Torn projecting tongues favour the hanging, back side of the arm.
        drop = cuff*(.013 + .025*sin(a + .5) - .028*cos(a) + .016*sin(4*a + side))
        if species == WARDEN:
            relief += .15*cuff*sin(a - .8) - .105*cuff
            drop *= 1.58
        elif part == 'breeches':
            drop *= .54
    return np.column_stack((x + side*u*relief, y + v*relief, z - drop))


def _armour(p, part):
    x, y, z = p.T
    side = np.sign(x.mean())
    if part == 'pauldron':
        # The single flat shoulder bone was stretched far past the elbow
        # line by the clavicle fit. Seat the tip back over the sleeve.
        return np.column_stack((.217 + .73*(x-.217), y - .041 + .13*(x-.23),
                                z + .032 + .18*(x-.23)))
    if part == 'shoulder':
        return np.column_stack((x + side*(.044 + .12*(1.51-z)), y - .048,
                                z + .050 - .016*side))
    # Turn the edge-on slabs into a pair of lapped, face-out scales. They
    # still have the flat broken planes, taper and distinct chest weights.
    high = part == 'breast'
    u = side*x - .103
    v = y + (.226 if high else .265)
    h = z - (1.32 if high else 1.11)
    return np.column_stack((side*(.089 + .63*u + 1.02*v - .16*h),
                            (-.193 if high else -.205) - .89*u + .48*v + .20*h,
                            z + .013*side + (.008 if high else .039)))


# Seven stations per beam, as in the forest rack. The first ring of every
# main beam remains exactly where it came through the hood or headband.
# Draw in millimetres from its centre: out, back, up. Distinct handed cuts,
# including broken ends; no recursive fans of progressively smaller copies.
def _pattern(species, side):
    right = side < 0
    if species == WARDEN:
        # Stag: a high, hollow lyre with a long inner brow tine, an outer
        # fork and a much lower back sweep. One palm has lost its last tine.
        if right:
            beam = [(0,0,0),(42,9,67),(107,18,114),(179,44,159),
                    (224,91,228),(233,121,311),(206,126,384)]
        else:
            beam = [(0,0,0),(44,10,61),(112,23,106),(187,57,142),
                    (235,104,208),(257,132,270),(253,151,307)]
        return beam, [44,36,31,29,23,15,5] if right else [44,36,32,28,24,19,14], [
            (1, 22, (40,-66,76), (52,-91,164) if right else (33,-102,137)),
            (2, 19, (104,19,205), (79,47,296) if right else (101,68,335)),
            (3, 19, (265,13,172), (329,-4,242) if right else (314,-22,206)),
            (4, 15, (208,167,282), (160,209,349) if right else (189,203,302)),
            (5, 12, (290,106,345), (312,89,410)) if right else
            (3, 14, (198,90,231), (175,78,301)),
        ]
    if species == STALKER:
        # Roe: low, swept rapidly back, very little spread at the tips.
        beam = [(0,0,0),(33,6,44),(76,25,77),(114,71,105),
                (132,131,130),(126,191,162),(103,231,194)] if right else [
                (0,0,0),(35,6,41),(81,21,75),(121,62,117),
                (145,121,146),(149,175,168),(137,207,189)]
        forks = [(2, 17, (89,-27,136), (68,-32,212) if right else (105,-49,173)),
                 (3, 14, (178,73,110), (213,94,161) if right else (207,78,129))]
        if not right:
            forks.append((4, 13, (148,137,202), (123,148,258)))
        return beam, [39,30,25,21,16,10,4], forks
    if not side:
        # The short split stump in the middle of the Gallowsroot crown.
        return ([(0,0,0),(0,13,46),(-9,37,98),(-27,44,146),
                 (-19,56,195),(-26,80,234),(-22,84,252)],
                [33,29,24,23,16,14,11], [(3, 16, (25,64,180), (42,100,236))])
    # Pollarded hawthorn: abrupt elbows, short broken limbs and an uneven
    # pair of outward-reaching crooks framing the central snag.
    beam = [(0,0,0),(37,6,53),(92,17,94),(132,8,153),
            (197,22,188),(207,63,247),(244,91,304)] if right else [
            (0,0,0),(35,6,52),(91,18,102),(119,56,158),
            (172,83,203),(173,109,268),(151,98,340)]
    return beam, [42,34,31,28,24,20,10 if right else 6], [
        (2, 21, (148,-46,85), (218,-65,114) if right else (203,-59,138)),
        (3, 20, (107,18,233), (121,4,280) if right else (89,67,304)),
        (4, 18, (254,-24,184), (300,-40,241) if right else (268,53,255)),
        (5, 13, (180,122,292), (125,145,329)) if right else
        (5, 14, (216,150,276), (244,163,314)),
    ]


def _pieces(bm, materials):
    """Connected in the authored mesh, not just within one GLB UV island.

    Use coordinates only as keys, never weld the actual Blender vertices.
    In particular the masks can have coincident, independently shaded panels.
    """
    at = defaultdict(list)
    for f in bm.faces:
        if materials[f.material_index] not in ('Void', 'Ember'):
            for v in f.verts:
                at[f.material_index, tuple(v.co)].append(f)
    while at:
        (slot, _), stack = at.popitem()
        faces = set()
        while stack:
            f = stack.pop()
            if f not in faces:
                faces.add(f)
                for v in f.verts:
                    stack.extend(at.pop((slot, tuple(v.co)), ()))
        yield materials[slot], faces


def _graph(faces):
    adjacent = defaultdict(set)
    for f in faces:
        a, b, c = (tuple(v.co) for v in f.verts)
        adjacent[a].update((b, c))
        adjacent[b].update((c, a))
        adjacent[c].update((a, b))
    return adjacent


def _rings(faces):
    # In merge_tubes some cap fans run to a *different* beam's centre.
    # Recover rings by edge distance, not position or vertex order. Only
    # use closed seven-ring pieces; both fans will get true local centres.
    adj = _graph(faces)
    caps = sorted((v for v in adj if len(adj[v]) > 6),
                  key=lambda v: sum(u[2] for u in adj[v]))
    base, tip = caps
    rings = [adj[base]]
    seen = {base, tip} | rings[0]
    for _ in range(6):
        ring = set().union(*(adj[v] for v in rings[-1])) - seen
        rings.append(ring)
        seen.update(ring)
    centres = np.array([np.mean(sorted(r), axis=0) for r in rings])
    return faces, adj, caps, rings, centres


def _bend(piece, path, radii, pin=False):
    faces, adj, (base, tip), rings, centres = piece
    axis = _unit(np.gradient(path, axis=0))
    if pin:
        axis[0] = _unit(centres[1] - centres[0])
    # Parallel-transport a section instead of switching the reference axis
    # at vertical. Follow actual neighbouring rails around each new ring,
    # including where the forest tube frame made a quarter turn.
    first = min(rings[0])
    u = _unit(first - centres[0])
    old_axis = _unit(centres[-1] - centres[0])
    moved = {base: path[0], tip: path[-1] + axis[-1]*min(.008, radii[-1]*.0013)}
    for j, ring in enumerate(rings):
        if j:
            first = min(adj[first] & ring, key=lambda v: (np.linalg.norm(v - np.array(first)), v))
        start = first - centres[j]
        order = sorted(ring, key=lambda v: np.arctan2(np.dot(v - centres[j], np.cross(old_axis, start)),
                                                       np.dot(v - centres[j], start)) % (2*np.pi)
                       if v != first else 0.)
        u = _unit(u - axis[j]*np.dot(u, axis[j]))
        w = np.cross(axis[j], u)
        for i, vertex in enumerate(order):
            angle = i*2.*np.pi/len(ring)
            rib = 1. + .066*sin(3*angle + .32*j) + .037*cos(2*angle - .54*j)
            offset = (u*cos(angle) + .86*w*sin(angle)) * (.001*radii[j]*rib)
            moved[vertex] = vertex if pin and not j else path[j] + offset
    verts = {v for f in faces for v in f.verts}
    for v in verts:
        v.co = moved[tuple(v.co)]
    # Some malformed source fans also caused the whole branch to be wound
    # inward. Use the closed volume after repairing the caps, across UV cuts.
    volume = 0.
    for f in faces:
        a, b, c = (np.asarray(v.co) - path[0] for v in f.verts)
        volume += np.dot(a, np.cross(b, c))
    if volume < 0.:
        for f in faces:
            f.normal_flip()


def _crown(bm, pieces, species, creature):
    closed = 112 if species == WARDEN else 98
    stock = [_rings(f) for f in pieces if len(f) == closed]
    # The fattest, lowest pedicles belong to the main beams; the rest of
    # the usable atlas strips become tines, in decreasing order of length.
    stock.sort(key=lambda b: b[-1][0, 2])
    roots = stock[:3 if species == ROOT else 2]
    offcuts = stock[len(roots):]
    offcuts.sort(key=lambda b: np.linalg.norm(b[-1][-1] - b[-1][0]))
    keep = set()
    t = np.linspace(0., 1., 7)[:, None]
    for root in roots:
        origin = root[-1][0]
        side = 0 if abs(origin[0]) < .01 else int(np.sign(origin[0]))
        scale = np.array([side or 1, 1, 1])*.001
        beam, radii, forks = _pattern(species, side)
        path = origin + np.array(beam)*scale
        _bend(root, path, radii, True)
        keep.update(root[0])
        if species == WARDEN:
            # Preserve the separate rear emergence in the hood lining.
            rear = origin + np.array([-.012*side, .065, -.030])/creature.fit_scale
            sweep = [(0,0,0),(21,31,34),(47,69,65),(83,120,78),
                     (120,167,89),(138,205,120),(142,228,161 if side < 0 else 134)]
            piece = offcuts.pop()
            _bend(piece, rear + np.array(sweep)*scale, [30,26,23,18,16,10,5])
            keep.update(piece[0])
        for j, thick, elbow, end in forks:
            piece = offcuts.pop()
            a, b, c = path[j], origin + scale*elbow, origin + scale*end
            tine = (1.-t)**2*a + 2.*(1.-t)*t*b + t*t*c
            if species == ROOT:
                tine += (.9*np.minimum(t, 1.-t)**2)*(2*b-a-c)
            broken = species == ROOT and j == 2 or species == STALKER and side > 0 and j == 3
            profile = [.95,1.,.84,.76,.69,.61,.53] if broken else [.96,1.,.84,.72,.59,.40,.21]
            _bend(piece, tine, np.maximum(3.2, thick*np.array(profile)))
            keep.update(piece[0])
    waste = {v for group in pieces for f in group if f not in keep for v in f.verts}
    bmesh.ops.delete(bm, geom=list(waste), context='VERTS')


def _cut(material, p, species):
    """Identify whole pattern pieces before any cuts, never by vertex ID."""
    lo, hi = p[:, 2].min(), p[:, 2].max()
    if material == 'Antler' and lo > 1.7:  # not Gallowsroot's claws
        return 'crown'
    if lo > 1.5 or hi > 1.65:  # heads, hoods, brow bands and underlying bodies
        return None
    if material == 'Cloth':
        if species == WARDEN:
            if lo < .3:
                return 'skirt'
            if lo < .95:
                return 'sleeve'
            if lo > 1.1:
                return 'mantle'
        elif species == STALKER:
            if lo > 1.38:
                return 'mantle'
            if lo > 1.19:
                return 'sleeve'
            if hi > 1.4:
                return 'tunic'
            return 'breeches' if hi < 1.10 else 'skirt'
        else:
            return 'sleeve' if lo > 1.1 else 'skirt'
    if material == 'Leather':
        if species == ROOT and hi > 1.5:
            return 'mantle'
        if species == STALKER and hi > 1.4:
            return 'strap'
        if lo > .95 and hi > 1.2:
            return 'bracer'
        if lo > .77 and hi > 1.05 and p[:, 0].min() < 0 < p[:, 0].max():
            return 'belt'
        if .09 < lo < .16 and .57 < hi < .65:
            return 'puttee'
    if material == 'Bark' and lo > .95:
        if p[:, 1].max() > 0.:
            return 'shoulder'
        return 'breast' if hi > 1.35 else 'rib_plate'
    if material == 'Bone' and species == STALKER and lo > 1.15:
        return 'pauldron' if hi > 1.5 else 'rib'
    if material == 'Moss':
        return 'moss'
    return None


def _refine(bm, pieces, species):
    # Subdivision can replace even the original BMVert handles. Carry the
    # piece ID on faces, which Blender copies to each of the child triangles,
    # and gather live vertices only after the last topology operation.
    layer = bm.faces.layers.int.get('pattern_piece')
    cuts = {'bracer': 3, 'puttee': 3, 'strap': 3, 'sleeve': 1 if species == WARDEN else 2,
            'breeches': 2, 'mantle': 1, 'skirt': 1, 'belt': 1, 'rib': 1}
    for count in (1, 2, 3):
        edges = {e for f in bm.faces if cuts.get(pieces[f[layer]]) == count for e in f.edges}
        if edges:
            bm.edges.index_update()
            bmesh.ops.subdivide_edges(bm, edges=sorted(edges, key=lambda e: e.index),
                                      cuts=count, use_grid_fill=True)
    blocks = defaultdict(set)
    for f in bm.faces:
        if f[layer]:
            blocks[f[layer]].update(f.verts)
    deform = bm.verts.layers.deform.active
    for i, verts in blocks.items():
        # Adjacent fan rows can use different sets of four bones.
        for v in verts:
            weights = v[deform]
            if len(weights) <= 4:
                continue
            ranked = sorted(weights.items(), key=lambda pair: (-pair[1], pair[0]))
            total = sum(w for _, w in ranked[:4])
            for group, _ in ranked[4:]:
                del weights[group]
            for group, weight in ranked[:4]:
                weights[group] = weight / total
        _tailor_piece(list(verts), pieces[i], species)
    bm.faces.layers.int.remove(layer)


def _tailor_piece(verts, part, species):
    p = np.array([tuple(v.co) for v in verts])
    x, y, z = p.T
    if part == 'mantle':
        q = _mantle(p, species)
    elif part == 'skirt':
        q = _skirt(p, species)
    elif part == 'belt':
        q = _girdle(p, species)
    elif part == 'tunic':
        q = _tunic(p)
    elif part in ('bracer', 'puttee', 'sleeve', 'breeches'):
        q = _limb(p, species, part)
    elif part == 'strap':
        # Flatten the round X into crossing hide straps. Lower ends tuck
        # behind the sloped girdle instead of projecting past the waist.
        t = np.clip((1.483 - z)/.357, 0., 1.)
        direction = np.sign(x[z > 1.45].mean())
        line = direction*(.146 - .234*t)
        q = np.column_stack((x + .40*(x-line),
                             -.075 - .072*t - .031*sin(np.pi*t) + .51*(y + .069 + .106*t)
                             + direction*.006*sin(np.pi*t), z - .022*t))
    elif part == 'rib':
        q = np.column_stack((x, y - .037*_bell(z - 1.353, .115) - .009,
                             z + .012*sin(20*x)))
    elif part == 'moss':
        # Keep the little mats bedded in their garments. Translate the mat
        # as a whole rather than pleating it or stretching it over a seam.
        centre = p.mean(axis=0, keepdims=True)
        if species == WARDEN:
            layer = _skirt if centre[0, 2] < 1. else _mantle
            q = p + (layer(centre, species) - centre)
        elif species == STALKER:
            q = p + ([0., -.033, 0.] if y.mean() > 0 else [0., .013, -.035])
        else:
            q = p + ([0., .039, .013] if y.mean() > 0 else [.021, -.023, 0.])
    else:
        q = _armour(p, part)
    for v, point in zip(verts, q):
        v.co = point


def _normals(mesh, old, layer):
    # Keep every untouched loop normal, including the new mask. For the
    # recut triangles, angle-weight on the *geometric* vertex across UV
    # cuts. The slab facets, unlike cloth, deliberately don't share light.
    count = len(mesh.loops)
    ids = np.empty(count, dtype=np.int32)
    mesh.attributes[layer].data.foreach_get('value', ids)
    mesh.attributes.remove(mesh.attributes[layer])
    normals = np.empty((count, 3), dtype=np.float32)
    still = ids > 0
    normals[still] = old[ids[still]-1]
    vertex = np.empty(count, dtype=np.int32)
    mesh.loops.foreach_get('vertex_index', vertex)
    points = np.empty(len(mesh.vertices)*3, dtype=np.float32)
    mesh.vertices.foreach_get('co', points)
    tri = points.reshape(-1, 3)[vertex[~still]].astype(np.float64).reshape(-1, 3, 3)
    a, b = np.roll(tri, -1, axis=1) - tri, np.roll(tri, 1, axis=1) - tri
    cross = np.cross(a, b)
    angle = np.arctan2(np.linalg.norm(cross, axis=2), np.sum(a*b, axis=2))
    face = _unit(cross).reshape(-1, 3)
    smooth = ids[~still] == 0
    keys = np.round(tri.reshape(-1, 3)[smooth], 6)
    unique, index = np.unique(keys, axis=0, return_inverse=True)
    sums = np.zeros_like(unique)
    np.add.at(sums, index.ravel(), face[smooth]*angle.ravel()[smooth, None])
    face[smooth] = _unit(sums)[index.ravel()]
    normals[~still] = face
    mesh.normals_split_custom_set(normals.tolist())
    mesh.update()


def tailor(species, skin, creature) -> None:
    """Cut only the Watcher copy. The runt shares the warden's finished skin."""
    mesh = skin.data
    old = np.empty(len(mesh.loops)*3, dtype=np.float32)
    mesh.corner_normals.foreach_get('vector', old)
    materials = [m.name.removeprefix('Forest_') for m in mesh.materials]
    bm = bmesh.new()
    bm.from_mesh(mesh)
    tag = bm.loops.layers.int.new('tailor_corner')
    piece_id = bm.faces.layers.int.new('pattern_piece')
    for f in bm.faces:
        for loop, index in zip(f.loops, mesh.polygons[f.index].loop_indices):
            loop[tag] = index + 1
    crown = []
    pieces = [None]
    for material, faces in _pieces(bm, materials):
        verts = {v for f in faces for v in f.verts}
        part = _cut(material, np.array([tuple(v.co) for v in verts]), species)
        if part is None:
            continue
        flat = part in ('pauldron', 'shoulder', 'breast', 'rib_plate')
        for f in faces:
            for loop in f.loops:
                loop[tag] = -1 if flat else 0
        if part == 'crown':
            crown.append(faces)
        else:
            if part == 'rib':
                # Like the antlers, the second sewn rib has foreign fan centres.
                adj = _graph(faces)
                centres = {p: np.mean(sorted(ns), axis=0) for p, ns in adj.items()
                           if len(ns) == 6 and all(len(adj[q]) == 5 for q in ns)}
                for v in verts:
                    if tuple(v.co) in centres:
                        v.co = centres[tuple(v.co)]
            for f in faces:
                f[piece_id] = len(pieces)
            pieces.append(part)
    _crown(bm, crown, species, creature)
    _refine(bm, pieces, species)
    # Never triangulate the separately authored mask quads.
    quads = [f for f in bm.faces if len(f.verts) > 3 and next(iter(f.loops))[tag] == 0]
    if quads:
        bmesh.ops.triangulate(bm, faces=quads)
    layer = tag.name
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    _normals(mesh, old.reshape(-1, 3), layer)
