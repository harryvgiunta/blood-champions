"""Original Nightmare blood spawn, in metres (+Y up, bite towards -Z).

The mantle is a single sleeve turning back inside itself at the lips. Patches
of that sleeve grow into organs, teeth and limbs; each palm in turn forks into
three digits. Build on welded control vertices, then split *only the corners*
that need different paint coordinates. This keeps the smooth rest normals and
skin assignments identical across atlas seams in the VAT feed.
"""
from math import atan2, cos, pi, sin, tanh

import numpy as np


_TAU = 2 * pi
_N = 48
_HIDE, _FLESH, _IVORY, _SAC = range(4)
_BANDS = ((.012, .488), (.512, .688), (.712, .863), (.887, .988))


def _v(x, y, z):
    return np.array((x, y, z), dtype=float)


def _unit(v):
    return v / np.linalg.norm(v)


def _mix(a, b, t):
    return (1 - t) * a + t * b


def _bind(*pairs):
    result = {}
    for j, w in pairs:
        if w > 0:
            result[j] = result.get(j, 0.) + w
    total = sum(result.values())
    return tuple((j, w / total) for j, w in result.items())


def _scar(form, x, y, z):
    """Distance in rest metres to a seam of scar tissue, and its local strength."""
    if form == 0:
        # Paired compression collars swell around the limbless crop.
        arc = z + .24*abs(x) - .16*y
        return min(abs(arc-.22), abs(arc-.03)), min(1., max(0., 4*y))
    if form == 1:
        # A stitch runs obliquely from the raised commissure onto the shoulder.
        seam = y - .51 - .32*x + .24*z + .035*sin(8*z)
        return abs(seam), min(1., max(0., 3.5*(x+.16)))
    if form == 2:
        # Rearward-pointing paired chevrons cross the moving shoulder blades.
        arc = z - .56*abs(x) + .11*y
        return min(abs(arc+.38), abs(arc+.15)), min(1., max(0., 5*(y-.44)))
    # Three longitudinal burns fan out from the nape towards the coronet.
    spread = .22 - .23*z
    return min(abs(x), abs(abs(x)-spread)), min(1., max(0., 6*(y-.65)))


def _pigment(form, p, material, v, value):
    x, y, z = p
    # Broken longitudinal vessels, not lighting. The large markings have to
    # survive a shoulder-camera mip; the hide atlas supplies the fine grain.
    flow = 12*x + 7*y + 3*z + 2.2*sin(7*z - 3*y) + .7*sin(12*y + z)
    vessel = max(0., cos(flow))**8
    whorl = .5 + .5*sin(1.6*flow + 2*sin(4*y - x))
    if material == _HIDE:
        c = (.80 + .13*whorl - .24*vessel, .52 + .17*whorl - .26*vessel,
             .55 + .12*whorl - .15*vessel)
        dist, strength = _scar(form, x, y, z)
        # Broad plum welt, with a narrower rim of healed rose. At this mesh
        # density a hairline alone vanishes between the longitudinal loops.
        welt = strength * max(0., 1-dist/.12)
        seam = strength * max(0., 1-dist/.058)
        c = tuple(_mix(_mix(k, dark, welt), pale, seam) for k, dark, pale in
                  zip(c, (.44,.18,.32), (1.,.89,.82)))
    elif material == _FLESH:
        c = (.94 - .13*vessel, .65 + .16*whorl - .13*vessel, .70 + .10*whorl)
    elif material == _IVORY:
        c = (.99, .74 + .24*v, .59 + .32*v)
    else:
        # The reticulated yolk is present even in the nonvolatile morph.
        net = max(0., cos(23*x + 12*z + 1.4*sin(21*y)))**6 * (1 - .7*v)
        c = (1 - .15*net, .91 - .40*net, .68 - .35*net)
    return (*[float(np.clip(k*value, 0., 1.)) for k in c], float(material != _SAC))


class _Skin:
    def __init__(self):
        self.p, self.w, self.joints = [], [], []
        self.corners, self.faces, self.lookup = [], [], {}

    def joint(self, name, parent, pivot):
        self.joints.append((name, parent, tuple(map(float, pivot))))
        return len(self.joints) - 1

    def point(self, p, w):
        self.p.append(np.asarray(p, dtype=float))
        self.w.append(w)
        return len(self.p) - 1

    def centre(self, ring):
        return np.mean([self.p[i] for i in ring], axis=0)

    def corner(self, i, mat, u, v, ink):
        key = (i, mat, u, v, ink)
        if key not in self.lookup:
            self.lookup[key] = len(self.corners)
            self.corners.append(key)
        return self.lookup[key]

    def strip(self, a, b, mat, v0, v1, ink0=1., ink1=1., omit=(), seam=0):
        n = len(a)
        for i in range(n):
            if i in omit:
                continue
            k = (i+1) % n
            u0, u1 = (i-seam) % n / n, ((i-seam) % n + 1) / n
            s = self.corner(a[i], mat, u0, v0, ink0)
            t = self.corner(a[k], mat, u1, v0, ink0)
            q = self.corner(b[i], mat, u0, v1, ink1)
            r = self.corner(b[k], mat, u1, v1, ink1)
            self.faces.extend(((s, q, r), (s, r, t)))

    def seal(self, ring, end, mat, v0, v1, ink0=1., ink1=1.):
        n = len(ring)
        for i in range(n):
            a = self.corner(ring[i], mat, i/n, v0, ink0)
            b = self.corner(ring[(i+1) % n], mat, (i+1)/n, v0, ink0)
            tip = self.corner(end, mat, (i+.5)/n, v1, ink1)
            self.faces.append((b, a, tip))

    def export(self, form):
        src = np.array([c[0] for c in self.corners])
        p = np.asarray(self.p)
        tri = np.asarray(self.faces, dtype=np.int32)
        geom = src[tri]
        a, b, c = p[geom[:, 0]], p[geom[:, 1]], p[geom[:, 2]]
        area = np.cross(b-a, c-a)
        n = np.zeros_like(p)
        for column in geom.T:
            np.add.at(n, column, area)
        normals = n[src]
        normals /= np.linalg.norm(normals, axis=1)[:, None]
        uv, colors = [], []
        for i, mat, u, v, ink in self.corners:
            uv.append((_mix(*_BANDS[mat], u), .016 + .968*v))
            colors.append(_pigment(form, p[i], mat, v, ink))
        return dict(positions=p[src].astype(np.float32), normals=normals.astype(np.float32),
                    uv=np.asarray(uv, np.float32), colors=np.asarray(colors, np.float32),
                    triangles=tri, joints=self.joints, weights=[list(self.w[i]) for i in src])


# Longitudinal section of the outer haunch, hinged hood, rolled lip, gum
# shelves, palate folds and finally the oesophageal stricture (z, width, height).
_PROFILE = (
    (.545,.18,.24), (.506,.42,.52), (.432,.66,.74), (.326,.83,.89),
    (.207,.92,.97), (.081,.97,1.), (-.052,1.,.98), (-.157,1.01,.98),
    (-.249,.98,1.01), (-.319,1.,.97), (-.375,.966,.951), (-.421,.982,.965),
    (-.451,.925,.895), (-.441,.853,.818), (-.372,.802,.765),
    (-.330,.823,.774), (-.298,.776,.723), (-.240,.735,.682),
    (-.174,.619,.562), (-.131,.624,.562), (-.068,.467,.402),
    (-.023,.425,.354), (.051,.247,.217), (.095,.144,.126))


def _section(form, r, i):
    z, width, height = _PROFILE[r]
    f = min(1., r/10.)
    a = _TAU*i/_N
    c, s = cos(a), sin(a)
    bulge = 1 + .032*sin(3*a + 3*z) + .025*cos(5*a - 5*z + form)
    # Oblique costal furrows merge into the commissures; in the lining they
    # run the other way, pleating the palate towards an off-centre stricture.
    if r < 12:
        pleat = .047*cos(22*z + 2.8*s + .9*sin(2*a)) * (.25 + .75*c*c)
    else:
        pleat = .061*cos(9*a - 7*z + .55*sin(3*a))
    bulge += pleat
    w = (.558, .492, .470, .504)[form]
    h = (.406, .427, .358, .402)[form]
    cy = (.350, .367, .564, .558)[form]
    lower = max(0., -s)
    bonnet = max(0., s)
    # Roll the outer hide into these jaw profiles and ease them back out
    # through the palate. No offsets on the ventral pads or the deep throat.
    lip = sin(.5*pi*min(1., max(0., (r-6)/5.)))**2
    lip *= sin(.5*pi*min(1., max(0., (22-r)/8.)))**2
    # Gullet: flared slipper sole and squat transverse split. Hook: sheared
    # off-centre hood. Strider: tucked, rising keel. Crown: cusped mitre.
    if form == 0:
        width *= 1 + .15*lower
        height *= 1 - .18*f*bonnet
        # A broad shovel jaw with thick squared jowls and a short overbite.
        width *= 1 + .17*lip*c*c
        height *= 1 - .14*lip*bonnet
        z -= lip*(.070*bonnet + .084*lower*c*c)
    elif form == 1:
        height *= 1 + .15*c*bonnet
        cy += .062*c*f
        # The arm-side commissure forms a projecting, downturned beak;
        # the opposite cheek stays recessed in the swept-back web.
        beak = max(0., c)**3 * lip
        cy -= .075*beak
        z -= .155*beak
        width *= 1 + .12*beak
    elif form == 2:
        width *= 1 - .24*lower
        cy -= .095*(1-f)
        # Two forward prongs in the lower gum, separated by a cleft chin.
        fork = lower * sin(2*a)**2 * lip
        width *= 1 + .20*fork
        cy += .045*lower**8*lip
        z -= .125*fork
    else:
        width *= 1 + .15*bonnet - .13*lower
        height *= 1 + .16*bonnet*(.5+.5*cos(5*a + .6))**3
        # A three-tined mantle crest; valleys continue into the scalloped lip
        # rather than sprouting separate horns or masking the lymph pearl.
        tine = bonnet * (.5+.5*cos(8*(a-pi/2)))**2
        cy += .102*tine*lip
        z -= .055*tine*lip
    # Pull the corners rearward. Upper and lower lips project independently;
    # the bite pivots behind both, not at the centre of a face disc.
    z += f*(.127*c**4 - .069*bonnet - .076*lower + .023*sin(3*a + form))
    x = w * width * np.sign(c)*abs(c)**.92 * bulge + .031*sin(5*z + .8*form)
    y = cy + h*height*np.sign(s)*abs(s)**.88 * bulge + .019*sin(2*a + 5*z)*width
    if form < 2:
        # The creeping sole bears weight behind the jaw. Turn the chin up
        # from there through the gum roll, keeping the lip loops rounded.
        t = min(1., max(0., (r-6)/5.))
        y += (.055, .078)[form] * lower * (t*t*(3-2*t))
    if form < 2 and r < 12:
        # Compressed creeping foot: paired weight-bearing longitudinal pads.
        sole = .018*(.5+.5*cos(17*x)) + .012*(.5+.5*sin(21*z))
        y = max(0., y, sole-.020)
    return _v(x, y, z)


class _Mantle:
    def __init__(self, mesh, form, mantle, jaw, crown):
        self.mesh = mesh
        self.rings, self.holes = [], set()
        for r in range(len(_PROFILE)):
            row = []
            for i in range(_N):
                s = sin(_TAU*i/_N)
                # Skin the cheeks as elastic webs between the two lip halves.
                lead = min(1., max(0., (r-3)/8))
                if r > 16:
                    lead *= max(.18, 1 - (r-16)*.13)
                upper = .5 + .5*tanh(4*s)
                w = _bind((mantle, 1-lead), (jaw, lead*(1-upper)), (crown, lead*upper))
                row.append(mesh.point(_section(form, r, i), w))
            self.rings.append(row)

    def socket(self, r, i, depth, span):
        """Perimeter of an excised quad patch; clockwise looking in."""
        for k in range(r, r+depth):
            for a in range(i, i+span):
                cell = (k, a % _N)
                if cell in self.holes:
                    raise ValueError('overlapping sculpt sockets')
                self.holes.add(cell)
        walk = ([(r, a) for a in range(i, i+span)] +
                [(k, i+span) for k in range(r, r+depth)] +
                [(r+depth, a) for a in range(i+span, i, -1)] +
                [(k, i) for k in range(r+depth, r, -1)])
        return [self.rings[k][a % _N] for k, a in walk]

    def close(self, mantle):
        mesh, rows = self.mesh, self.rings
        end = mesh.point(mesh.centre(rows[0])+_v(0, 0, .027), ((mantle, 1.),))
        mesh.seal(list(reversed(rows[0])), end, _HIDE, .035, 0., .78, .76)
        # Deep wine-black fundus giving way to bands of raised pink gum.
        stain = (.97, 1., .92, .87, .91, .77, .63, .70, .46, .37, .21, .14, .10)
        for r, (a,b) in enumerate(zip(rows, rows[1:])):
            omit = {i for i in range(_N) if (r, i) in self.holes}
            if r < 11:
                mesh.strip(a,b,_HIDE,(r+.4)/11.4,(r+1.4)/11.4,
                           .78+.19*r/11,.78+.19*(r+1)/11,omit,seam=36)
            else:
                mesh.strip(a,b,_FLESH,(23-r)/12,(22-r)/12,
                           stain[r-11],stain[r-10],omit,seam=36)
        end = mesh.point(mesh.centre(rows[-1])+_v(.006,.009,.049), ((mantle, 1.),))
        mesh.seal(rows[-1], end, _FLESH, 0., .012, .10, .071)


def _sweep(mesh, base, knots, lateral, *, floor=False, flute=0.):
    """Loft cross-sections normal to the bent centreline, starting *on* skin.

    Knots: (world centre, broad radius, narrow radius, weights, material of
    incoming strip, longitudinal UV, pigment). The local broad axis stays
    referenced to the limb's plane; a V reset marks the start of a new island.
    """
    prev, p0 = base, mesh.centre(base)
    phase = None
    old_v, old_ink, old_mat = 0., .85, None
    for k, (p, rx, ry, weights, mat, v, ink) in enumerate(knots):
        tangent = _unit(p-p0)
        if k+1 < len(knots):
            tangent = _unit(tangent + _unit(knots[k+1][0]-p))
        wide = _unit(lateral - np.dot(lateral, tangent)*tangent)
        narrow = np.cross(wide, tangent)
        if phase is None:
            d = mesh.p[base[0]]-p0
            phase = atan2(np.dot(d,narrow), np.dot(d,wide))
        row = []
        for j in range(len(base)):
            a = phase + _TAU*j/len(base)
            relief = 1 + flute*cos(3*a + 1.8*v)
            pos = p + relief*(rx*cos(a)*wide + ry*sin(a)*narrow)
            if floor:
                pos[1] = max(0., pos[1])
            row.append(mesh.point(pos, weights))
        mesh.strip(prev, row, mat, old_v if old_mat == mat else 0., v, old_ink, ink)
        prev, p0, old_v, old_ink, old_mat = row, p, v, ink, mat
    return prev


def _dentition(mesh, body, form, jaw, crown):
    # Two staggered arcades; the second is sparse, visible in the gaps. Each
    # tooth has its own raised socket, neck, curved swollen blade and fine tip.
    for r, sites in ((13, range(0,48,2)), (16, (3,8,13,18,23,27,32,39,44))):
        for i in sites:
            canine = r == 13 and i in (4,18,28,42)
            span = 2 if canine else 1
            base = body.socket(r, i, 1, span)
            p = mesh.centre(base)
            a = _TAU*(i + span*.5)/_N
            s, c = sin(a), cos(a)
            bone = crown if s > 0 else jaw
            w = ((bone, 1.),)
            reach = (.078+.059*abs(s)+.022*sin(5.7*i + form)) * (1.51 if canine else 1.)
            if r == 16:
                reach *= .59
            inward = _unit(_v(-.70*c, -s, 0)) * reach
            bend = _v(.019*sin(3*a+form), .004*c, -.039 if r == 13 else -.016)
            if canine:
                # Exaggerate lateral blades rather than the central incisors
                # that the bake uses to fit and measure the closing bite.
                if form == 1 and c > 0:
                    bend += _v(.027, 0, -.047)
                    inward *= 1.20
                elif form == 2 and s < 0:
                    bend += _v(.021*c, 0, -.043)
                elif form == 3 and s > 0:
                    inward *= 1.25
            # Carry the actual gum footprint up the blade (sharper labial edge
            # than a revolved cone), rolling back into the cavity at the tip.
            prev, old_t, old_ink = base, 0., .89
            for t, width, mat, v, ink in ((.12,.91,_FLESH,.98,1.),
                                         (.22,.73,_IVORY,.12,.87),
                                         (.56,.48,_IVORY,.51,.97),
                                         (.83,.21,_IVORY,.81,1.)):
                q = p + inward*t + bend*(4*t*(1-t)) + _v(0,0,.038*t*t)
                row = [mesh.point(q + (mesh.p[j]-p)*width, w) for j in base]
                mesh.strip(prev,row,mat,0. if mat == _IVORY and old_t == .98 else old_t,
                           v,old_ink,ink)
                prev, old_t, old_ink = row, v, ink
            tip = mesh.point(p + inward + _v(-.008*c,0,.048), w)
            mesh.seal(prev,tip,_IVORY,.81,1.)


def _tongue_and_sac(mesh, body, form, jaw, crown):
    base = body.socket(18, 33, 2, 6)
    p = mesh.centre(base)
    tongue = mesh.joint('tongue', jaw, p)
    sign = 1 if form % 2 else -1
    knots = []
    # A grooved, recurving tongue lying on the lower shelf rather than a ball
    # blocking the throat. The distal blade peels sideways past the incisors.
    for dx, dy, dz, rx, ry, w, t in ((.008,.024,-.042,.093,.032,.13,.15),
            (.024,.018,-.122,.091,.037,.47,.36), (.043,.031,-.208,.077,.035,.78,.55),
            (.069,.055,-.286,.067,.025,.94,.73), (.109,.063,-.344,.046,.018,1.,.87),
            (.139,.049,-.365,.022,.012,1.,.96)):
        knots.append((p+_v(sign*dx,dy,dz),rx,ry,_bind((tongue,w),(jaw,1-w)),
                      _FLESH,t,.73+.26*t))
    end = _sweep(mesh,base,knots,_v(1,0,0),flute=.17)
    mesh.seal(end,mesh.point(p+_v(sign*.160,.029,-.371),((tongue,1.),)),_FLESH,.96,1.)

    # Thick eyelid seated into the front-facing slope, with a pear-shaped
    # amber lymph pearl coming out of it. Only the pearl gets the fuse mask.
    i = (5, 15, 6, 14)[form]
    base = body.socket(7, i, 3, 5)
    p = mesh.centre(base)
    sac = mesh.joint('sac_0', crown, p)
    a = _TAU*(i+2.5)/_N
    axis = _unit(_v(.68*cos(a), .90*sin(a), -.66))
    lateral = _unit(_v(-sin(a),cos(a),.09))
    knots = []
    for t,rx,ry,mat,v,ink in ((.017,.146,.100,_HIDE,.72,.88),
            (.033,.132,.091,_HIDE,.94,1.), (.047,.126,.088,_SAC,.16,.89),
            (.083,.121,.086,_SAC,.42,1.), (.119,.089,.067,_SAC,.68,1.),
            (.138,.052,.038,_SAC,.89,1.)):
        w = min(1., t/.09)
        knots.append((p+axis*t+.15*t*lateral,rx,ry,_bind((sac,w),(crown,1-w)),mat,v,ink))
    end = _sweep(mesh,base,knots,lateral,flute=.044)
    mesh.seal(end,mesh.point(p+.149*axis+.024*lateral,((sac,1.),)),_SAC,.89,1.)


def _digits(mesh, palm, tip_bone, side, leg, large, form, dorsal):
    # Partition the distal pad itself. The triangle fans share the two web
    # edges at each fork; there are no overlapping tubes or open wrist ends.
    p = mesh.centre(palm)
    w = ((tip_bone, 1.),)
    hub = mesh.point(p, w)
    n = len(palm)
    parts = [[palm[i % n] for i in range(k*n//3, (k+1)*n//3+1)] + [hub]
             for k in range(3)]
    parts.sort(key=lambda part: mesh.centre(part)[0])
    for finger, base in zip((-1,0,1), parts):
        q = mesh.centre(base)
        length = (.153 if leg else .246)*large*(1. if finger == 0 else .86)
        d = _v(.30*side + .50*finger, 0, -1.)*length
        lift = .039 if leg else .057
        drop = .016 if leg else .114*large
        curl = 0.
        if not leg:
            # Keep the sockets and first knuckles apart, then turn the nail
            # towards the prey. The planted metatarsal pads never curl.
            if form == 1 and finger == side:
                d *= 1.36               # main sickle beside two short graspers
                lift += .053
                curl = -.097*side
            elif form == 2:
                d[0] += .086*finger      # wide three-tooth rake
                d[2] -= .042
            elif dorsal:
                d[0] -= .064             # the overhead hand folds to the left
                lift += .034
                curl = .050
        knots = []
        for t, ry, rx, dy, mat, uv, ink in ((.16,.030,.037,.008,_HIDE,.69,.93),
                (.33,.028,.036,.019,_HIDE,.93,1.), (.44,.024,.031,.032,_IVORY,.14,.82),
                (.69,.019,.023,lift,_IVORY,.48,.97), (.90,.010,.013,.36*lift-.46*drop,_IVORY,.80,1.)):
            pos = q + t*d + _v(curl*t**3,dy,0)
            knots.append((pos,rx*large,ry*large,w,mat,uv,ink))
        end = _sweep(mesh,base,knots,_v(1,0,0),floor=leg)
        pt = q + d + _v(curl-.014*finger,-drop,.014)
        pt[1] = max(.005, pt[1])
        mesh.seal(end,mesh.point(pt,w),_IVORY,.80,1.)


def _limb(mesh, body, form, mantle, index, leg=False):
    # Opposed elbows enclose clear space on either side of the face. The
    # crown's third arm arches up from behind the hood, not out of its mouth.
    side = 1 if index % 2 == 0 else -1
    if leg:
        fore = index < 2 and form == 2
        r = 6 if fore else 2
        i = 41 if side == 1 else 27
    elif index == 2:
        r, i = 2, 11
    else:
        r, i = (5 if index == 0 else 4), (0 if side == 1 else 21)
    base = body.socket(r, i, 2, 3)
    p = mesh.centre(base)
    if leg:
        # Stifle thrust forward, hock back, broad three-part metatarsal pad.
        knee = p + _v(side*(.18 if fore else .22), -.065, -.14 if fore else -.105)
        wrist = _v(p[0]+side*(.27 if fore else .31), .080, p[2]+(.01 if fore else .12))
        palm = wrist + _v(.059*side,-.057,-.121)
        girth = .75 if fore else .90
    elif index == 2:
        knee = p + _v(-.245,.389,.078)
        wrist = knee + _v(-.286,-.112,-.242)
        palm = wrist + _v(-.081,-.055,-.140)
        girth = .91
    else:
        lift = (.255, .207, .133, .238)[form] * (1 if side == 1 else .45)
        knee = p + _v(side*(.34+.034*form), lift, .151 if side == 1 else .088)
        wrist = knee + _v(side*(.166 if side == 1 else .096), -.205,-.376)
        palm = wrist + _v(.032*side,-.061,-.163)
        girth = (1.16 if form == 1 else 1.)*(1 if side == 1 else .87)
    prefix = ('leg' if leg else 'arm') + '_' + str(index) + '_'
    upper = mesh.joint(prefix+'upper', mantle, p)
    lower = mesh.joint(prefix+'lower', upper, knee)
    hand = mesh.joint(prefix+('foot' if leg else 'hand'), lower, wrist)
    knots = []

    def knot(pos, rx, ry, a, b, t, v, ink):
        knots.append((pos, rx*girth, ry*girth, _bind((a,1-t),(b,t)), _HIDE,v,ink))

    # Mid-belly swells taper into the tendon; support loops either side of
    # each pivot share the load as the animator flexes the two joints.
    knot(_mix(p,knee,.26),.111,.105,mantle,upper,.75,.12,.93)
    knot(_mix(p,knee,.59),.103,.093,mantle,upper,1.,.25,1.)
    knot(_mix(p,knee,.86),.082,.073,upper,lower,.13,.37,.89)
    knot(knee,.086,.081,upper,lower,.48,.46,.77)
    knot(_mix(knee,wrist,.24),.092,.078,upper,lower,.90,.56,.99)
    knot(_mix(knee,wrist,.59),.068,.057,upper,lower,1.,.69,.93)
    knot(wrist,.051,.043,lower,hand,.46,.80,.77)
    knot(_mix(wrist,palm,.53),.077,.047,lower,hand,.95,.90,.98)
    knot(palm,.100,.048 if leg else .051,lower,hand,1.,.98,.92)
    # Positive width follows a consistent side even through a bent elbow.
    lateral = _unit(_v(1.,-.29*side,.34*side))
    end = _sweep(mesh,base,knots,lateral,floor=leg,flute=.078)
    _digits(mesh,end,hand,side,leg,girth,form,not leg and index == 2)


def sculpt(form: int) -> dict:
    """Return one rest mesh and bind data (0 Gullet, 1 Hook, 2 Strider, 3 Crown).

    All indices are zero-based. Parent -1 is the stationary root. The sac's
    COLOR.a=0 is a material selector, not transparency. No RNG, scene state,
    external source files, baked lighting, or exporter dependencies.
    """
    if form not in (0,1,2,3):
        raise ValueError('blood spawn form must be 0, 1, 2 or 3')
    mesh = _Skin()
    root = mesh.joint('root', -1, (0,0,0))
    y = (.350,.367,.564,.558)[form]
    mantle = mesh.joint('mantle', root, (0,y,.10))
    jaw = mesh.joint('jaw', mantle, (0,y-.057,-.124))
    crown = mesh.joint('crown', mantle, (.008,y+.039,-.116))
    body = _Mantle(mesh,form,mantle,jaw,crown)
    _dentition(mesh,body,form,jaw,crown)
    _tongue_and_sac(mesh,body,form,jaw,crown)
    for i in range(form):
        _limb(mesh,body,form,mantle,i)
    for i in range((0,0,4,2)[form]):
        _limb(mesh,body,form,mantle,i,leg=True)
    body.close(mantle)
    return mesh.export(form)
