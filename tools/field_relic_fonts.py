"""Two freestanding carved springs. Dimensions are metres, Y up; no back plates."""

from math import cos, hypot, pi, sin, sqrt, tau


def _triangle_strip(m, a, b, field, v0, v1, repeat):
    """Stitch CCW meridian samples, splitting non-planar flutes at the diagonal."""
    n = max(len(a), len(b))
    for i in range(n):
        j = (i + 1) % n
        u = (i % repeat) / repeat
        w = ((i % repeat) + 1) / repeat
        if len(a) == 1:
            m.face([a[0], b[j], b[i]], field, [((u+w)/2, v0), (w, v1), (u, v1)])
        elif len(b) == 1:
            m.face([a[i], a[j], b[0]], field, [(u, v0), (w, v0), ((u+w)/2, v1)])
        else:
            m.face([a[i], a[j], b[j]], field, [(u, v0), (w, v0), (w, v1)])
            m.face([a[i], b[j], b[i]], field, [(u, v0), (w, v1), (u, v1)])


def _vessel(m, meridian, shape, n, repeat):
    # Each entry names the material on the slope *arriving* at that ring.
    previous = None
    distance = 0
    for radius, y, flare, lift, field in meridian:
        ring = [shape(a*tau/n, radius, y, flare, lift) for a in range(n if radius else 1)]
        if previous is not None:
            # A course about one palm high should not stretch the entire stone tile.
            v0 = distance % 1
            v1 = min(1, v0 + max(.07, hypot(radius-pr, y-py)*2.4))
            _triangle_strip(m, previous, ring, field, v0, v1, repeat)
            distance = 0 if v1 == 1 else v1
        previous, pr, py = ring, radius, y


def _bloom(a, radius, y, flare, lift):
    lobe = (.5 + .5*cos(8*a))**1.35
    r = radius + flare*lobe
    return (r*sin(a), y + lift*lobe, r*cos(a))


def _quill_bowl(a, radius, y, flare, lift):
    # Narrow prow to the left; thicker bank at the quill socket on the right.
    s, c = sin(a), cos(a)
    return (-.04 + radius*s, y + lift*(.5 + .5*s)**2,
            radius*c*(.67 + .17*s) + flare*(1 - c*c))


def _blade(m, sections, fields):
    """Lenticular carving: pointed ends and a keel on *both* faces.

    Each section is (centre, transverse unit axis, half breadth, ridge height).
    The normals follow the centreline, so even a barb curling over the spout
    presents a finished underside rather than the reverse of a card.
    """
    rings = []
    for i, (p, w, breadth, depth) in enumerate(sections):
        if i in (0, len(sections)-1):
            rings.append([p])
            continue
        before, after = sections[i-1][0], sections[i+1][0]
        dx, dy, dz = (after[k]-before[k] for k in range(3))
        nx, ny, nz = w[1]*dz-w[2]*dy, w[2]*dx-w[0]*dz, w[0]*dy-w[1]*dx
        scale = depth / sqrt(nx*nx + ny*ny + nz*nz)
        h = (nx*scale, ny*scale, nz*scale)
        rings.append([tuple(p[k] + h[k] for k in range(3)),
                      tuple(p[k] + breadth*w[k] for k in range(3)),
                      tuple(p[k] - h[k] for k in range(3)),
                      tuple(p[k] - breadth*w[k] for k in range(3))])
    for i, (a, b) in enumerate(zip(rings, rings[1:])):
        v, v1 = i/(len(rings)-1), (i+1)/(len(rings)-1)
        for j, field in enumerate(fields):
            k = (j+1) % 4
            u, u1 = ((.5, 1), (1, .5), (.5, 0), (0, .5))[j]
            if len(a) == 1:
                m.face([a[0], b[k], b[j]], field, [(.5, v), (u1, v1), (u, v1)])
            elif len(b) == 1:
                m.face([a[j], a[k], b[0]], field, [(u, v), (u1, v), (.5, v1)])
            else:
                m.face([a[j], a[k], b[k]], field, [(u, v), (u1, v), (u1, v1)])
                m.face([a[j], b[k], b[j]], field, [(u, v), (u1, v1), (u, v1)])


def _pool(m, outline, impact, y, field, amplitude):
    # A continuous meniscus with raised wavefronts, not discs painted on a lid.
    prev = [(*impact[:1], y + amplitude, impact[1])]
    for fraction, level in ((.08, .65), (.19, -.28), (.28, .42), (.39, -.2),
                            (.56, .22), (.75, -.08), (.94, 0), (1., .12)):
        ring = []
        for i, (x, _, z) in enumerate(outline):
            t = fraction + .012*sin(tau*3*i/len(outline)) * sin(pi*fraction)
            ring.append((impact[0]+(x-impact[0])*t, y+amplitude*level,
                         impact[1]+(z-impact[1])*t))
        # This traversal goes outward across the surface, opposite to the last
        # (inward-running) course of the vessel. Reverse the angular direction.
        ring.reverse()
        _triangle_strip(m, prev, ring, field, 0, .75, 6)
        prev = ring


def life_font(m):
    """The carnelian calyx: an eight-lobed reliquary with a welling heart."""
    meridian = [
        (0, 0, 0, 0, 'basalt'), (.35, 0, .043, 0, 'basalt'),
        (.414, .042, .042, 0, 'basalt'), (.414, .087, .042, 0, 'basalt'),
        (.394, .108, .04, 0, 'brass'), (.354, .123, .038, 0, 'rose'),
        (.341, .151, .038, 0, 'rose'), (.295, .17, .03, .022, 'brass'),
        (.215, .234, .031, .024, 'rose'), (.156, .34, .027, 0, 'rose'),
        (.141, .455, .028, 0, 'rose'), (.166, .48, .022, 0, 'brass'),
        (.183, .502, .017, 0, 'brass'), (.176, .529, .016, 0, 'basalt'),
        (.171, .546, .022, 0, 'brass'), (.197, .618, .028, .013, 'rose'),
        (.295, .688, .042, .014, 'rose'), (.421, .755, .045, .022, 'rose'),
        (.514, .839, .052, .025, 'rose'), (.573, .948, .054, .03, 'rose'),
        (.59, 1.029, .058, .057, 'rose'), (.603, 1.053, .057, .068, 'brass'),
        (.594, 1.076, .055, .073, 'rose'), (.554, 1.071, .056, .071, 'brass'),
        (.545, 1.04, .055, .052, 'rose'), (.522, 1.038, .054, 0, 'rose'),
        (.469, .932, .047, 0, 'rose'), (.344, .861, .027, 0, 'basalt'),
        (.133, .824, .008, 0, 'basalt'), (0, .82, 0, 0, 'basalt')]
    _vessel(m, meridian, _bloom, 48, 6)

    # Raised, facet-cut blood petals laid into the shoulders of the cup.
    for i in range(8):
        a = tau*i/8
        w = (cos(a), 0, -sin(a))
        for profile, fields in [
                ([(.217,.605,0,0), (.35,.708,.051,.027), (.502,.802,.096,.045),
                  (.603,.934,.093,.044), (.642,1.045,.052,.028), (.648,1.111,0,0)],
                 ('rose','basalt','rose','rose')),
                ([(.369,.126,0,0), (.295,.206,.05,.018), (.192,.313,.039,.023),
                  (.169,.429,.016,.013), (.169,.465,0,0)], ('brass','rose','rose','brass'))]:
            _blade(m, [((r*sin(a), y, r*cos(a)), w, width, h) for r,y,width,h in profile], fields)
        # Teardrop cut mounted on the ridge; outline and ruby face read in relief.
        profile = [(.531,.804,0,0), (.589,.862,.022,.009),
                   (.624,.916,.036,.014), (.64,.956,.018,.008), (.64,.968,0,0)]
        _blade(m, [((r*sin(a), y, r*cos(a)), w, width, h) for r,y,width,h in profile],
               ('ichor','brass','brass','ichor'))

    _pool(m, [_bloom(i*tau/48, .524, 1.038, .054, 0) for i in range(48)],
          (0, 0), 1.038, 'ichor', .016)
    m.lathe([(.114,1.032), (.126,1.053), (.09,1.072), (.064,1.111),
             (.073,1.145), (.053,1.19), (.021,1.218), (0,1.224)], 'ichor', n=20)
    for i in range(4):
        a = tau*i/4 + pi/8
        path = []
        for j in range(9):
            t = j/8
            r = .043 + .16*t
            path.append((r*sin(a+.15*t), 1.157+.19*t-.32*t*t, r*cos(a+.15*t)))
        m.tube(path, [.023,.023,.02,.016,.014,.012,.011,.014,.024], 'ichor', n=7)


def _shaft(t):
    return (.413+.162*sin(pi*t)-.524*t*t, .399+2.19*t-1.159*t*t,
            -.044-.096*sin(pi*t)+.092*t)


def _barb(m, start, side, index):
    # The two webs advance unequal distances along the quill. Each overlaps
    # its neighbour at the heel but peels free into an individually notched tip.
    spread = sin(pi*(.09+.86*start))**.74
    reach = spread*(.257 if side < 0 else .197)
    advance = (.119+.103*spread)*(1 if side < 0 else .88)
    sections = []
    for s, width, h in [(0,0,0), (.18,.043,.018), (.43,.058,.025),
                         (.69,.046,.02), (.88,.024,.011), (1,0,0)]:
        t = start + advance*s
        x,y,z = _shaft(t)
        dx = .162*pi*cos(pi*t)-1.048*t
        dy = 2.19-2.318*t
        length = hypot(dx, dy)
        tx, ty = dx/length, dy/length
        offset = side*reach*(.8*sin(s*pi/2) + .2*s)
        p = (x+ty*offset, y-tx*offset,
             z + side*(.112*s + .053*sin(pi*s))*spread + .048*s*s)
        sections.append((p, (tx,ty,0), width*spread, h*spread))
    fields = ('jade', 'jade', 'silver' if index % 4 == 0 else 'jade', 'jade')
    _blade(m, sections, fields)


def wind_font(m):
    """The kingfisher spring: a swept quill over a low canoe-shaped trough."""
    meridian = [
        (0, 0, 0, 0, 'basalt'), (.383, 0, .014, 0, 'basalt'),
        (.448,.035,.017,.008,'basalt'), (.471,.093,.019,.012,'basalt'),
        (.462,.117,.019,.014,'silver'), (.427,.142,.02,.021,'basalt'),
        (.447,.186,.023,.043,'jade'), (.538,.246,.029,.061,'jade'),
        (.631,.337,.035,.076,'jade'), (.669,.415,.038,.084,'jade'),
        (.676,.462,.04,.091,'silver'), (.665,.486,.04,.098,'jade'),
        (.614,.489,.037,.086,'silver'), (.594,.462,.036,.02,'jade'),
        (.586,.45,.036,0,'jade'), (.522,.355,.029,0,'jade'),
        (.384,.299,.012,0,'basalt'), (0,.284,0,0,'basalt')]
    _vessel(m, meridian, _quill_bowl, 36, 6)
    # Three swept incisions each flank. Their turn follows the belly rather
    # than wrapping the trough in the life vessel's horizontal mouldings.
    for side in (0, 1):
        for k in range(3):
            pts = []
            for j in range(10):
                t = j/9
                a = -.89+.51*k + .63*t
                if side:
                    a = pi-a
                p = _quill_bowl(a, .511+.142*t+.017*sin(pi*t),
                                .226+.166*t, .026+.011*t, .058+.026*t)
                pts.append(p)
            m.tube(pts, [.003,.009,.011,.011,.011,.01,.009,.008,.006,.003], 'silver', n=5)

    _pool(m, [_quill_bowl(i*tau/36, .589, .45, .036, 0) for i in range(36)],
          (-.321,.09), .45, 'spring', .028)
    m.tube([_shaft(i/20) for i in range(21)],
           [.071-.045*(i/20) for i in range(21)], 'brass', n=10)
    for i in range(11):
        t = .072+i*.069
        _barb(m, t, -1, i)
        _barb(m, t+.024, 1, i+1)
    # Give the terminal tine a narrow silver nib feeding a curling vein of water.
    tip = _shaft(1)
    m.tube([_shaft(.938), _shaft(.98), tip, (tip[0]-.041,tip[1]-.016,tip[2]+.005)],
           [.031,.034,.031,.021], 'silver', n=10)
    for strand in range(2):
        path, radii = [], []
        for i in range(19):
            t = i/18
            sway = sin(pi*t)*(.031 if strand else -.019)
            path.append((tip[0]-.032-.184*t-.012*sin(pi*t) + sway*sin(t*tau),
                         tip[1]-.011-.126*t-.862*t*t,
                         tip[2]+.005+.038*t + sway*cos(t*tau)))
            radii.append((.018 if strand else .024) * (1-.44*sin(pi*t)) + .017*t**5)
        m.tube(path, radii, 'spring', n=8)
    for i in range(5):
        a = tau*i/5+.26
        path = []
        for j in range(7):
            t = j/6
            r = (.079+.023*cos(2*a))*t
            path.append((-.321+r*sin(a), .463+.308*t*(1-t)-.016*t,
                         .09+r*cos(a)))
        m.tube(path, [.019,.018,.013,.009,.007,.006,.009], 'spring', n=6)
