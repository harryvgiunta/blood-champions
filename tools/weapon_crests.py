"""Original armory crests in socket space. Boards face -Z; staff crowns grow toward -Z."""

from math import cos, sin, tau


_SIDES = (-1, 1)


def _axial(m, mat, profile, n=12, smooth=True):
    m.tube(mat, [(0, 0, z) for z, r in profile], [r for z, r in profile],
           n=n, smooth=smooth, ref=(1, 0, 0))


def _plate(m, mat, outline, base, top, inset=.93):
    """Convex relief. A very small top makes a chased ridge instead of a flat plaque."""
    cx = sum(x for x, y in outline) / len(outline)
    cy = sum(y for x, y in outline) / len(outline)
    m.loft(mat, [[(x, y, base) for x, y in outline],
                 [(cx + inset * (x - cx), cy + inset * (y - cy), top)
                  for x, y in outline]], smooth=False)


def _stud(m, x, y, z, r, mat='brass', back=False):
    depth = r if back else -r
    m.tube(mat, [(x, y, z - depth * .28), (x, y, z + depth * .32),
                 (x, y, z + depth * .62)], [r, r, r * .62], n=7)


def _ferrule(m, finish, trim):
    _axial(m, finish, [(-.090, .022), (-.098, .030), (-.116, .030),
                       (-.143, .027), (-.174, .028)], smooth=False)
    m.band(trim, -.109, -.121, .031, n=12)
    m.band(trim, -.161, -.173, .030, n=12)


def _ember_staff(m):
    # Scorched facets show between the two oxblood panels and at the foot.
    _axial(m, 'char', [(-.112, .026), (-.420, .028), (-.703, .026),
                       (-1.145, .026), (-1.505, .029), (-1.617, .034),
                       (-1.840, .022)], smooth=False)
    _ferrule(m, 'iron', 'brass')
    for start, end in ((-.638, -.925), (-1.062, -1.414)):
        _axial(m, 'red', [(start, .027), (start - .009, .029),
                          (end + .009, .029), (end, .027)])
        for z in (start, end + .012):
            m.band('brass', z, z - .012, .030, n=12)
    for z in (-.305, -.991, -1.512):
        m.band('iron', z, z - .044, .0295, n=12)
        m.band('brass', z - .017, z - .027, .030, n=12)

    # A fluted chalice opens into four swept, gilded ribs. Leave broad windows
    # between them: the molten core should still read across a moving silhouette.
    _axial(m, 'iron', [(-1.546, .027), (-1.569, .041), (-1.604, .039),
                       (-1.636, .054), (-1.681, .087), (-1.698, .081)],
           n=16, smooth=False)
    m.band('brass', -1.567, -1.584, .044)
    m.band('brass', -1.673, -1.692, .088)
    m.band('ember', -1.598, -1.609, .042)
    for i in range(4):
        a = tau * (i + .5) / 4
        # The prongs turn back out at their tips like flame finials.
        rib = [(-1.637, .046, .024), (-1.689, .081, .022),
               (-1.748, .116, .017), (-1.804, .126, .014),
               (-1.857, .112, .013), (-1.902, .081, .013),
               (-1.928, .078, .009), (-1.949, .091, .002)]
        ux, uy = cos(a), sin(a)
        m.tube('iron', [(r * ux, r * uy, z) for z, r, w in rib],
               [(w, w * .74) for z, r, w in rib], n=8, smooth=False, ref=(-uy, ux, 0))
        m.tube('brass', [((r + w * .62) * ux, (r + w * .62) * uy, z)
                         for z, r, w in rib],
               [w * .34 for z, r, w in rib], n=6)
        # Short intermediate petals clasp the ember at its widest point.
        a += tau / 8
        m.tube('brass', [(r * cos(a), r * sin(a), z) for r, z in
                         ((.072, -1.678), (.092, -1.721), (.096, -1.755), (.086, -1.79))],
               [(.016, .008), (.025, .012), (.014, .009), (.002, .002)],
               n=6, smooth=False, ref=(-sin(a), cos(a), 0))

    # Offset and twist the facets rather than stacking concentric spheres.
    flame = [(-1.684, .048, 0, 0), (-1.733, .081, -.003, .005),
             (-1.789, .089, .004, .002), (-1.836, .071, .009, -.007),
             (-1.887, .047, -.006, -.011), (-1.926, .025, -.014, .002),
             (-1.962, .003, .008, .009)]
    rings = []
    for k, (z, r, x, y) in enumerate(flame):
        angles = [j * tau / 9 + k * .21 for j in range(9)]
        rings.append([(x + r * cos(a), y + r * sin(a), z) for a in angles])
    m.loft('ember', rings, smooth=False)
    for s in _SIDES:
        m.tube(('ember', (.98, .58, .32)),
               [(s * .047, 0, -1.768), (s * .077, .006, -1.822),
                (s * .081, .016, -1.863), (s * .067, .026, -1.904)],
               [.033, .027, .017, .002], n=7, smooth=False)


def _bone_staff(m):
    # Long ivory pieces with swollen joints under narrow sinew ties.
    _axial(m, 'bone', [(-.116, .026), (-.215, .029), (-.416, .026),
                       (-.532, .029), (-.59, .027), (-.78, .026),
                       (-.958, .029), (-1.014, .027), (-1.24, .026),
                       (-1.414, .029), (-1.506, .030), (-1.690, .024)])
    _ferrule(m, ('leather', .7), 'cord')
    for z in (-.523, -.949, -1.404):
        m.band('leather', z + .019, z - .051, .0295, n=12)
        m.wrap('cord', z + .012, z - .044, .028, 3, thickness=.002, n=10)
    for z in (-.627, -1.061):
        _axial(m, 'teal', [(z, .027), (z - .012, .029),
                           (z - .196, .029), (z - .211, .027)])
        for edge in (z, z - .201):
            m.band(('bone', .76), edge, edge - .010, .030, n=12)

    _axial(m, 'leather', [(-1.467, .028), (-1.492, .037), (-1.553, .039),
                          (-1.603, .047), (-1.634, .035)])
    m.wrap('cord', -1.489, -1.553, .037, 4, thickness=.004, n=12)
    # Skull faces across the shaft (+Y). A flattened facial plane seats the
    # two dark orbital wells; the occiput rounds away on the other side.
    skull = [(-1.566, .031, .055, -.008), (-1.604, .042, .063, -.019),
             (-1.646, .068, .064, -.046), (-1.703, .081, .064, -.071),
             (-1.739, .074, .058, -.067), (-1.767, .052, .041, -.047),
             (-1.782, .026, .017, -.021)]
    section = [(-.68, 1), (.68, 1), (.94, .81), (1, .53), (.81, .2),
               (.43, .035), (0, 0), (-.43, .035), (-.81, .2), (-1, .53), (-.94, .81)]
    m.loft('bone', [[(w * x, low + t * (high - low), z) for x, t in section]
                    for z, w, high, low in skull])
    for s in _SIDES:
        # Paired recurved horns, dark root sheaths and pale growth rings.
        horn = [(s * x, y, z) for x, y, z in
                ((.05, -.006, -1.681), (.095, -.011, -1.669),
                 (.134, -.017, -1.68), (.156, -.019, -1.717),
                 (.151, -.01, -1.754), (.127, .009, -1.788), (.127, .009, -1.8075))]
        m.tube(('bone', (.84, .73, .60)), horn, [.039, .036, .032, .026, .019, .009, .002],
               n=10, ref=(0, 1, 0))
        m.tube('leather', horn[:2], [.044, .038], n=10)
        m.tube('cord', [(s * .084, -.010, -1.672), (s * .097, -.011, -1.669)],
               [.041, .039], n=10)
        # Raised brows, arched cheek bones and sloping eye hollows.
        socket = [(s * x, z) for x, z in ((.009, -1.682), (.049, -1.701),
                                          (.061, -1.683), (.047, -1.652), (.018, -1.654))]
        m.loft(('char', .32), [[(x, y, z) for x, z in socket] for y in (.044, .068)],
               smooth=False)
        m.tube('bone', [(s * .002, .059, -1.686), (s * .029, .069, -1.702),
                        (s * .057, .056, -1.71), (s * .076, .026, -1.691)],
               [.012, .015, .015, .009], n=8)
        m.tube('bone', [(s * .061, .054, -1.69), (s * .067, .055, -1.65),
                        (s * .043, .064, -1.638), (s * .025, .06, -1.609)],
               [.011, .013, .011, .008], n=8)
        # Splayed vertebral processes give the reverse its own silhouette.
        for k in range(3):
            z = -1.496 - k * .045
            m.tube(('bone', .85), [(s * .022, -.015, z), (s * (.049 + k * .008), -.03, z),
                                    (s * (.069 + k * .01), -.021, z - .034)],
                   [.016, .013, .003], n=7)
        for x in (.008, .024):
            m.tube('bone', [(s * x, .047, -1.582), (s * x, .049, -1.562),
                            (s * x, .045, -1.548 + x * .34)], [.010, .008, .005], n=6)
    m.loft(('char', .4), [[(0, y, -1.649), (.013, y, -1.604), (-.013, y, -1.604)]
                          for y in (.055, .067)], smooth=False)
    m.tube(('bone', .83), [(0, -.023, -1.56), (0, -.05, -1.645),
                           (0, -.071, -1.707), (0, -.038, -1.763)],
           [.015, .019, .014, .005], n=7)


def _returns(m, finish, pin):
    # The live GripBar occupies z=.145 between these two sockets. Leave the
    # full middle span open, including on boards with a dished reverse.
    for s in _SIDES:
        y = s * .120
        m.box(finish, (0, y, .039), (.124, .061, .022), bevel=.007)
        for x in (-.044, .044):
            _stud(m, x, y, .05, .008, pin, back=True)
        m.tube(finish, [(0, y, z) for z in (.046, .058, .077, .125, .145, .163)],
               [(.035, .025), (.032, .023), (.021, .016),
                (.021, .016), (.026, .019), (.022, .015)], n=10, ref=(1, 0, 0))
        _stud(m, 0, y, .163, .011, pin, back=True)


def _plank(m, mat, left, right, bottom, top):
    # End cuts can rake independently. Loft along the grain, with a small
    # chamfer on each long edge to catch light in the plank seams.
    corners = [(left, -.018), (left + .005, -.023), (right - .005, -.023),
               (right, -.018), (right, .020), (right - .005, .025),
               (left + .005, .025), (left, .020)]
    m.loft(mat, [[(x, a + (b - a) * (x - left) / (right - left), z)
                  for x, z in corners] for a, b in (bottom, top)], smooth=False)


def _wood(m):
    # Staggered hut boards. The cut ends, rather than a circular metal hoop,
    # define the ragged outline. Each lashing passes through a real gap.
    ends = [((-.133, -.249), (.125, .25)), ((-.266, -.321), (.249, .303)),
            ((-.309, -.343), (.322, .351)), ((-.357, -.351), (.342, .356)),
            ((-.331, -.316), (.324, .307)), ((-.324, -.245), (.321, .265)),
            ((-.234, -.127), (.248, .132))]
    wood = [('oak', .8), ('ash', .52), 'oak', ('ash', .65),
            ('oak', .88), ('ash', .49), ('oak', .73)]
    for i, (bottom, top) in enumerate(ends):
        x = .095 * (i - 3)
        _plank(m, wood[i], x - .044, x + .044, bottom, top)
    for s in _SIDES:
        y = .12 * s
        m.box('oak', (0, y, .031), (.643, .047, .019), bevel=.005)
        m.box('leather', (0, y, -.028), (.651, .047, .016), bevel=.006)
        for i in range(6):
            x = (i - 2.5) * .095
            for lean in _SIDES:
                # Interlaced on the face, parallel on the two returns.
                front = -.043 - lean * .003
                path = [(x, y - .032, -.022), (x - lean * .013, y - .023, front),
                        (x + lean * .013, y + .023, front), (x, y + .032, -.022),
                        (x, y + .032, .026), (x + lean * .008, y + .022, .045),
                        (x + lean * .008, y - .022, .045), (x, y - .032, .026)]
                # Separate the two strands where they dive into the seam.
                path = [(u + lean * .0027, v, z) for u, v, z in path]
                m.tube('cord', path + path[:1], .0035, n=5, caps=False)
    # A salvaged hide lozenge with a pale split-sprig clan mark.
    _plate(m, 'leather', [(0, -.164), (.127, 0), (0, .164), (-.127, 0)], -.021, -.039)
    _plate(m, ('teal', .61), [(0, -.125), (.101, 0), (0, .125), (-.101, 0)], -.036, -.043)
    _plate(m, 'ash', [(0, -.103), (.013, .027), (0, .097), (-.013, .027)], -.041, -.052, .19)
    for s in _SIDES:
        for k in range(2):
            y = -.057 + k * .055
            _plate(m, 'ash', [(s * x, y + dy) for x, dy in
                               ((.004, 0), (.056, .035), (.072 - k * .022, .064), (.008, .028))],
                   -.041, -.05, .3)
        _stud(m, 0, s * .136, -.038, .009, 'iron')
    _returns(m, 'oak', 'iron')


def _rim(m, outline, start, steps):
    """Walk a moulding from the back to the front of a CCW silhouette."""
    previous = [(x * start[0], y * start[0], start[1]) for x, y in outline]
    for mat, scale, z in steps:
        ring = [(x * scale, y * scale, z) for x, y in outline]
        for i in range(len(ring)):
            m.face(mat, [previous[i - 1], ring[i - 1], ring[i], previous[i]])
        previous = ring


def _tower(m):
    outline = [(-.184, -.307), (.184, -.307), (.217, -.272), (.217, .272),
               (.184, .307), (-.184, .307), (-.217, .272), (-.217, -.272)]
    for i, tint in enumerate((.73, 1., .82, .91, .68)):
        x = (i - 2) * .082
        left = .268 if i == 0 else .292
        right = .268 if i == 4 else .292
        _plank(m, ('oak', tint), x - .0405, x + .0405, (-left, -right), (left, right))
    _rim(m, outline, (.845, .021), [('iron', .86, .034), ('iron', .975, .034),
                                    ('steel', 1., .026), ('iron', 1., -.024),
                                    ('steel', .975, -.036), ('iron', .891, -.036),
                                    ('brass', .87, -.036), ('iron', .85, -.021)])
    # The red gonfalon continues behind both cross bands.
    _plate(m, 'red', [(-.091, .278), (-.091, -.194), (0, -.263),
                      (.091, -.194), (.091, .278)], -.022, -.032, .97)
    for s in _SIDES:
        y = s * .182
        m.box('iron', (0, y, -.037), (.427, .061, .026), bevel=.006)
        m.box('steel', (0, y + s * .018, -.05), (.405, .007, .005), bevel=.002)
        m.box(('oak', .64), (0, s * .12, .031), (.387, .059, .02), bevel=.005)
        for x in (-.177, -.108, 0, .108, .177):
            _stud(m, x, y - s * .004, -.05, .011, 'brass' if x else 'steel')
        for t in _SIDES:
            _stud(m, .195 * s, .081 * t, -.036, .009, 'steel')
            _stud(m, .165 * s, .282 * t, -.036, .01)
            _stud(m, .158 * s, .12 * t, .041, .01, 'iron', back=True)
        # A pair of long gilt diamonds flank the masonry.
        _plate(m, 'brass', [(s * .142, -.117), (s * .165, 0),
                            (s * .142, .117), (s * .119, 0)], -.022, -.042, .13)
    # Argent gatehouse on red, with staggered battlements and a shadowed portcullis.
    m.box('steel', (0, -.038, -.04), (.159, .103, .019), bevel=.004)
    for s in (-1, 0, 1):
        x = s * .068
        top = .067 if s else .114
        low = -.099 if s else -.005
        width = .054 if s else .068
        m.box('steel', (x, (top + low) / 2, -.046), (width, top - low, .032), bevel=.005)
        m.box('brass', (x, top - .009, -.057), (width + .012, .017, .019), bevel=.003)
        for offset in (-1, 0, 1):
            m.box('edge', (x + offset * width * .39, top + .006, -.052),
                  (width * .24, .018, .019), bevel=.002)
        m.box('iron', (x, top - .043, -.062), (.012, .03, .005), bevel=.002)
    _plate(m, 'iron', [(-.031, -.09), (.031, -.09), (.031, -.036),
                       (.02, -.02), (0, -.011), (-.02, -.02), (-.031, -.036)], -.047, -.055)
    for x in (-.016, 0, .016):
        m.box('brass', (x, -.05, -.056), (.005, .053, .004))
    m.box('brass', (0, -.049, -.058), (.051, .005, .004))
    _returns(m, 'iron', 'brass')


def _kite(m):
    side = [(.083, -.233), (.179, -.042), (.229, .093), (.235, .164),
            (.218, .219), (.164, .268), (.085, .299)]
    outline = [(0, -.36)] + side + [(0, .311)] + [(-x, y) for x, y in reversed(side)]
    _plate(m, 'oak', outline, .027, -.021, .99)
    _plate(m, 'teal', [(x * .93, y * .93) for x, y in outline], -.02, -.028, .99)
    _rim(m, outline, (.865, .023), [('leather', .89, .033), ('iron', .98, .033),
                                    ('steel', 1., .022), ('steel', 1., -.028),
                                    ('edge', .979, -.039), ('iron', .906, -.039),
                                    ('brass', .881, -.04), ('brass', .866, -.026)])
    for s in _SIDES:
        for x, y in side[::2]:
            _stud(m, s * x * .94, y * .94, -.039, .0075)
        m.box('leather', (0, s * .12, .032), (.20 if s < 0 else .347, .043, .014), bevel=.005)
        for t in _SIDES:
            _stud(m, t * (.083 if s < 0 else .148), s * .12, .039, .008, back=True)
    # Long keel under the winged lily. The quills step down and shorten toward
    # the tail, leaving narrow wedges of petrol blue between the silver vanes.
    _plate(m, 'iron', [(0, -.339), (.036, .047), (0, .291), (-.036, .047)], -.026, -.05, .38)
    _plate(m, 'brass', [(0, -.311), (.018, .071), (0, .269), (-.018, .071)], -.036, -.062, .09)
    for s in _SIDES:
        for i in range(4):
            x = .195 - i * .019
            y = .197 - i * .064
            root = .08 - i * .036
            vane = [(.026, root), (x - .031, y - .053), (x, y), (.041, root + .031)]
            _plate(m, 'edge' if i == 0 else 'steel', [(s * u, v) for u, v in vane],
                   -.027, -.048, .25)
        _plate(m, 'brass', [(s * x, y) for x, y in
                            ((.013, .033), (.087, .137), (.078, .17), (.045, .144))],
               -.033, -.058, .17)
        _plate(m, 'brass', [(s * x, y) for x, y in
                            ((.012, -.153), (.105, -.053), (.073, -.108), (.017, -.183))],
               -.027, -.041, .24)
    _plate(m, 'brass', [(0, .087), (.031, .183), (0, .261), (-.031, .183)], -.036, -.067, .15)
    _plate(m, 'brass', [(0, -.045), (.056, .046), (0, .131), (-.056, .046)], -.034, -.068, .76)
    _plate(m, 'red', [(0, -.012), (.031, .046), (0, .102), (-.031, .046)], -.065, -.084, .4)
    _returns(m, 'iron', 'brass')


def _buckler(m):
    # Turned steel with a rolled lip, a dark nail channel, a shallow dish and
    # a high central dome. The reverse follows the dish back to the sockets.
    circle = [(cos(i * tau / 40), sin(i * tau / 40)) for i in range(40)]
    _rim(m, circle, (.134, .021), [('steel', .268, .032), ('iron', .313, .034),
                                   ('steel', .349, .029), ('edge', .36, .014),
                                   ('steel', .36, -.014), ('edge', .349, -.03),
                                   ('steel', .329, -.032), ('iron', .316, -.02),
                                   ('iron', .276, -.02), ('brass', .27, -.03),
                                   ('brass', .263, -.03), ('steel', .259, -.024),
                                   ('steel', .158, -.048), ('iron', .15, -.058),
                                   ('iron', .134, -.058)])
    _axial(m, 'iron', [(.031, .13), (.019, .143), (-.061, .142)], n=32)
    m.band('brass', -.054, -.073, .144, n=32)
    _axial(m, 'steel', [(-.067, .133), (-.084, .13), (-.111, .115),
                        (-.138, .086), (-.154, .05), (-.159, .027)], n=32)
    _stud(m, 0, 0, -.158, .026)
    for i in range(16):
        a = i * tau / 16
        _stud(m, .296 * cos(a), .296 * sin(a), -.02, .011, 'edge' if i % 2 else 'brass')
        # Swept fluting rises out of the sloping web, not a flat decal.
        flute = []
        for scale, rise in ((1., -.005), (.18, .013)):
            points = []
            for radius, angle in ((.157, -.13), (.194, .046), (.257, .164), (.199, -.09)):
                r = .201 + scale * (radius - .201)
                theta = a + angle * scale
                points.append((r * cos(theta), r * sin(theta), -.048 + (r - .158) * .238 - rise))
            flute.append(points)
        m.loft('steel' if i % 2 else 'edge', flute, smooth=False)
    _returns(m, 'iron', 'steel')


def build(make):
    _ember_staff(make('staff_fire'))
    _bone_staff(make('staff_bone'))
    _wood(make('shield_wood'))
    _tower(make('shield_tower'))
    _kite(make('shield_kite'))
    _buckler(make('shield_buckler'))
