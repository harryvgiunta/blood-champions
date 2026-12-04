"""Original field goods, authored in metres, Y up with the show face at +Z."""

from math import cos, hypot, pi, sin, sqrt, tau
from random import Random


def _polar(a, r, y):
    return (sin(a) * r, y, cos(a) * r)


def _walls(m, low, high, field, tint=1.0):
    for i in range(len(low)):
        j = (i + 1) % len(low)
        m.face([low[i], low[j], high[j], high[i]], field, tint=tint)


# The bilge of the cask. The hoops share its taper, not just its centre radius.
_CASK = [(0, .392), (.033, .405), (.18, .447), (.36, .482),
         (.56, .505), (.73, .508), (.91, .493), (1.09, .457),
         (1.225, .415), (1.256, .403)]


def _radius(y):
    for (lo, a), (hi, b) in zip(_CASK, _CASK[1:]):
        if y <= hi:
            return a + (b - a) * (y - lo) / (hi - lo)
    return _CASK[-1][1]


def _staves(m, rng):
    count = 18
    step = tau / count
    # An inner dark lining is visible in the narrow caulked seams.
    m.lathe([(0, 0)] + [(r - .028, y) for y, r in _CASK] + [(0, 1.256)],
            'soot', n=count * 2)
    for i in range(count):
        a = i * step
        crown = rng.uniform(.002, .010)
        shade = rng.uniform(.80, 1.06)
        rings = []
        for k, (y, r) in enumerate(_CASK):
            if k == len(_CASK) - 1:
                y += crown
            rings.append([_polar(a + t * step, r * scale, y) for t, scale in
                          ((-.481, .991), (-.443, 1), (0, 1.002),
                           (.443, 1), (.481, .991))])
        for lo, hi in zip(rings, rings[1:]):
            for j in range(4):
                uv = [(j / 4, lo[j][1] / 1.27), ((j + 1) / 4, lo[j + 1][1] / 1.27),
                      ((j + 1) / 4, hi[j + 1][1] / 1.27), (j / 4, hi[j][1] / 1.27)]
                m.face([lo[j], lo[j + 1], hi[j + 1], hi[j]], 'stave', uv, shade)
            for j, sign in ((0, -1), (-1, 1)):
                p, q = lo[j], hi[j]
                face = [p, q, (q[0] * .93, q[1], q[2] * .93),
                        (p[0] * .93, p[1], p[2] * .93)]
                m.face(face if sign < 0 else face[::-1], 'stave', tint=shade * .70)
        # Cut end grain exposed above the recessed barrel head.
        for j in range(4):
            p, q = rings[-1][j:j + 2]
            m.face([p, q, (q[0] * .923, q[1], q[2] * .923),
                    (p[0] * .923, p[1], p[2] * .923)], 'stave', tint=shade)


def _head(m):
    # Separate chord-cut head planks with a dark joint between neighbours.
    r = .385
    for i in range(7):
        lo = -r + 2 * r * i / 7 + .0016
        hi = -r + 2 * r * (i + 1) / 7 - .0016
        for j in range(4):
            a, b = (lo + (hi - lo) * k / 4 for k in (j, j + 1))
            x, u = sqrt(r * r - a * a), sqrt(r * r - b * b)
            m.face([(-x, 1.258, a), (-u, 1.258, b), (u, 1.258, b), (x, 1.258, a)],
                   'stave', [((p / r + 1) / 2, (z - lo) / (hi - lo)) for p, z in
                             ((-x, a), (-u, b), (u, b), (x, a))], .84 + .035 * (i % 4))


def _stud(m, angle, radius, y, size, field='iron'):
    # Low, forged hexagonal head standing normal to its band.
    def ring(factor, relief):
        return [(sin(angle) * (radius + relief) + cos(angle) * dx, y + dy,
                 cos(angle) * (radius + relief) - sin(angle) * dx)
                for j in range(6) for dx, dy in
                [(size * factor * cos(tau * j / 6), size * factor * sin(tau * j / 6))]]
    foot, tip = ring(1, 0), ring(.72, .009)
    _walls(m, foot, tip, field)
    m.face(tip, field)


def _blast_seal(m, angle):
    # A punched lozenge with the cooper's split-sun device. A flat badge seated
    # on the bilge keeps the fine negative cut in the shell readable at a distance.
    def place(x, y, depth):
        return (sin(angle) * depth + cos(angle) * x, .639 + y,
                cos(angle) * depth - sin(angle) * x)

    def stamp(poly, depth, field):
        m.face([place(x, y, depth) for x, y in poly], field)

    rim = [(0, -.202), (.178, -.085), (.178, .082), (0, .202),
           (-.178, .082), (-.178, -.085)]
    foot = [place(x, y, .467) for x, y in rim]
    top = [place(x, y, .512) for x, y in rim]
    _walls(m, foot, top, 'iron')
    stamp(rim, .512, 'brass')
    stamp([(x * .929, y * .929) for x, y in rim], .513, 'soot')
    # Two chipped halves beneath three flying sparks. Split the silhouette at
    # the crack and the lightning notch so every stamp is a convex face.
    fragments = [
        [(-.019, -.123), (-.048, -.109), (-.063, -.082), (-.061, -.068), (-.030, -.069)],
        [(-.030, -.069), (-.061, -.068), (-.059, -.059), (-.039, -.037), (-.012, -.032)],
        [(-.005, -.123), (.010, -.073), (.063, -.070), (.061, -.096), (.040, -.120)],
        [(.010, -.073), (.031, -.055), (.059, -.055), (.063, -.070)],
        [(.031, -.055), (.017, -.031), (.047, -.045), (.059, -.055)],
        [(-.015, -.018), (-.051, .091), (-.010, .052)],
        [(-.015, -.018), (-.010, .052), (.008, .142), (.020, .037)],
        [(-.045, -.016), (-.127, .044), (-.100, .082)],
        [(.036, -.015), (.101, .086), (.127, .054)],
    ]
    for poly in fragments:
        area = sum(p[0] * poly[(i + 1) % len(poly)][1] - p[1] * poly[(i + 1) % len(poly)][0]
                   for i, p in enumerate(poly))
        stamp(poly if area > 0 else poly[::-1], .516, 'ivory')


def _spent_braid(m):
    base = (-.10, 1.261, .045)
    # Ragged soot halo around the brass lip and a completely blackened cut end.
    rng = Random(116)
    outline = []
    for j in range(28):
        a, r = tau * j / 28, rng.uniform(.075, .123)
        outline.append((base[0] + r * sin(a), base[1], base[2] + .76 * r * cos(a)))
    for j, point in enumerate(outline):
        m.face([base, point, outline[(j + 1) % len(outline)]], 'soot', tint=.77)
    m.lathe([(.060, 0), (.062, .007), (.049, .020), (.027, .020), (.025, .009)],
            'brass', n=12, center=base)
    # Three twined surface strands; the centreline arches then droops to one side.
    for strand in range(3):
        path = []
        for j in range(49):
            t = j / 48
            x = base[0] + .29 * t * t
            y = base[1] + .012 + .72 * t - .60 * t * t
            z = base[2] + .060 * t
            dx, dy = .58 * t, .72 - 1.2 * t
            norm = hypot(dx, dy)
            twist = tau * (4.5 * t + strand / 3)
            path.append((x - .012 * dy / norm * cos(twist),
                         y + .012 * dx / norm * cos(twist), z + .012 * sin(twist)))
        m.tube(path[:37], [.013] * 37, ('leather', 'stave', 'leather')[strand], n=5)
        m.tube(path[36:], [.013 - .004 * j / 12 for j in range(13)], 'soot', n=5)


def powder_keg(m):
    """The cooper's split-sun cask: caulk, blued hoops, three spent rope yarns."""
    _staves(m, Random(214))
    _head(m)
    for i, (y, half) in enumerate(((.068, .033), (.321, .043), (.962, .045), (1.193, .032))):
        profile = [(_radius(y + d) + extra, y + d) for d, extra in
                   ((-half, -.001), (-half, .012), (-half + .006, .018),
                    (half - .006, .018), (half, .012), (half, -.001))]
        m.lathe(profile, 'iron', n=36)
        for j in range(12):
            _stud(m, tau * j / 12 + pi / 36 * (i % 2), _radius(y) + .015, y, .017)
    for i in range(4):
        _blast_seal(m, pi * i / 2)
    _spent_braid(m)


def _octagon(w, d, cut, y):
    return [(x, y, z) for x, z in ((-w + cut, d), (w - cut, d), (w, d - cut),
            (w, -d + cut), (w - cut, -d), (-w + cut, -d), (-w, -d + cut), (-w, d - cut))]


def _course(m, layers, fields, transform=None):
    rings = [_octagon(w, d, c, y) for y, w, d, c in layers]
    if transform:
        rings = [[transform(*p) for p in ring] for ring in rings]
    m.face(rings[0][::-1], fields[0])
    for i, (a, b) in enumerate(zip(rings, rings[1:])):
        _walls(m, a, b, fields[i])
    m.face(rings[-1], fields[-1])


def _mint(m, x, y, z, radius, number, tilt, rng):
    # Each coin has its own flan and rolled lip. Only the visible top of a
    # counted stack carries the raised die: a lozenge pierced by a square sun.
    n = 14
    dx, dz = tilt
    for k in range(number):
        cx = x + rng.uniform(-.003, .003)
        cz = z + rng.uniform(-.003, .003)
        base = y + radius * .95 * hypot(dx, dz) + k * .010
        angle = rng.uniform(0, tau)

        def pos(u, v, h):
            return (cx + u, base + h + dx * u + dz * v, cz + v)

        def ring(r, h):
            return [pos(r * sin(angle + j * tau / n), r * cos(angle + j * tau / n), h)
                    for j in range(n)]

        bottom, rim, top = ring(radius * .95, 0), ring(radius, .003), ring(radius * .98, .010)
        if dx or dz:
            m.face(bottom[::-1], 'coin')
        _walls(m, bottom, rim, 'brass')
        _walls(m, rim, top, 'coin')
        m.face(top, 'coin', tint=.92 + .06 * (k % 3))
        if k != number - 1:
            continue
        outer, inner = ring(radius * .86, .0118), ring(radius * .77, .0118)
        for j in range(n):
            jj = (j + 1) % n
            m.face([outer[j], outer[jj], inner[jj], inner[j]], 'brass')
        for j in range(4):
            a = angle + pi * j / 2
            poly = []
            for along, across in ((.58, 0), (.26, .20), (.12, 0), (.26, -.20)):
                poly.append(pos(radius * (along * sin(a) + across * cos(a)),
                                radius * (along * cos(a) - across * sin(a)), .012))
            m.face(poly, 'brass')


def _lid(m):
    # A single chased armour plate, held open on the rear pintle, no vault or slats.
    a = pi * .352
    def hinge(x, y, z):
        z += .367
        return (x, .795 + y * cos(a) + z * sin(a), -.341 - y * sin(a) + z * cos(a))

    _course(m, [(-.037, .561, .352, .073), (-.026, .590, .373, .082),
                (.031, .590, .373, .082), (.050, .562, .350, .073)],
            ['brass', 'iron', 'brass'], hinge)
    for side in (-1, 1):
        h = -.039 if side < 0 else .052
        def art(poly, offset, field):
            # CCW in local (x,z) faces the inner plate (-local Y).
            signed = sum(p[0] * poly[(i + 1) % len(poly)][1] - p[1] * poly[(i + 1) % len(poly)][0]
                         for i, p in enumerate(poly))
            if signed * side > 0:
                poly = poly[::-1]
            m.face([hinge(x, h + side * offset, z) for x, z in poly], field)

        for w, d, c, delta, mat in ((.528, .315, .073, 0, 'brass'), (.512, .299, .069, .001, 'iron'),
                                     (.395, .233, .12, .002, 'brass'), (.379, .218, .115, .003, 'jade')):
            art([(x, z) for x, _, z in _octagon(w, d, c, 0)], delta, mat)
        # Counterpoised assay pans, a tiered fulcrum and a notched crossbeam.
        def line(p, q, width):
            dx, dz = q[0] - p[0], q[1] - p[1]
            scale = width / (2 * hypot(dx, dz))
            v, w = -dz * scale, dx * scale
            art([(p[0] - v, p[1] - w), (q[0] - v, q[1] - w),
                 (q[0] + v, q[1] + w), (p[0] + v, p[1] + w)], .005, 'brass')
        art([(-.082, -.145), (.082, -.145), (0, -.092)], .006, 'brass')
        line((0, -.112), (0, .118), .022)
        art([(0, .16), (.026, .118), (0, .084), (-.026, .118)], .007, 'coin')
        for direction in (-1, 1):
            mid = direction * .159
            line((0, .087), (mid, .056), .018)
            for offset in (-.060, .060):
                line((mid, .056), (mid + offset, -.042), .009)
            art([(mid - .066, -.043), (mid + .066, -.043), (mid + .032, -.079),
                 (mid, -.089), (mid - .032, -.079)], .007, 'coin')
    for s in (-1, 1):
        x = s * .461
        m.tube([(x - .070, .799, -.34), (x + .070, .799, -.34)], [.043, .043], 'brass', n=10)
        # Folding lid stays, riveted at the elbow and leaning behind the sorting tray.
        elbow = (x, .914, -.122)
        m.tube([(x, .745, .036), elbow, hinge(x, -.047, -.075)], [.016, .020, .016], 'brass', n=6)
        m.tube([(x - .022, elbow[1], elbow[2]), (x + .022, elbow[1], elbow[2])],
               [.027, .027], 'iron', n=8)


def guild_cache(m):
    """An open counting-house deed safe with a shallow tray of struck specie."""
    _course(m, [(0, .565, .350, .087), (.040, .594, .374, .093), (.090, .594, .374, .093),
                (.114, .567, .349, .080), (.146, .547, .331, .074),
                (.672, .547, .331, .074), (.700, .572, .355, .083),
                (.716, .582, .361, .085), (.748, .582, .361, .085)],
            ['iron', 'iron', 'brass', 'iron', 'iron', 'brass', 'brass', 'iron'])
    # Four inset fields, chamfer posts, a pair of hanging iron carrying bails.
    for s in (-1, 1):
        for x in (-.344, .344):
            m.box((x, .412, s * .331), (.205, .412, .012), 'brass')
            m.box((x, .412, s * .338), (.184, .390, .005), 'iron')
            for y in (.252, .569):
                m.tube([(x, y, s * .340), (x, y, s * .351)], [.016, .011], 'brass', n=6)
        for end in (-1, 1):
            m.box((end * .512, .402, s * .296), (.085, .548, .087), 'brass', yaw=-end * s * pi / 4)
        for y in (.270, .557):
            m.box((s * .547, y, 0), (.010, .013, .459), 'brass')
        for z in (-.148, .148):
            m.tube([(s * .548, .481, z), (s * .596, .481, z)], [.049, .038], 'brass', n=10)
        m.tube([(s * .585, .483, -.149), (s * .625, .463, -.153), (s * .636, .370, -.139),
                (s * .636, .342, -.102), (s * .636, .342, .102), (s * .636, .370, .139),
                (s * .625, .463, .153), (s * .585, .483, .149)], [.022] * 8, 'iron', n=7)

    # An oversized escutcheon with a black ward and two linked rear hinge straps.
    for w, h, z, material in ((.154, .194, .333, 'brass'), (.131, .168, .339, 'iron'),
                               (.077, .092, .341, 'brass')):
        shape = [(0, -h), (w, -.052), (w, .052), (0, h), (-w, .052), (-w, -.052)]
        m.face([(x, .414 + v, z) for x, v in shape], material)
    m.face([(-.021, .372, .343), (.021, .372, .343), (.009, .418, .343),
            (-.009, .418, .343)], 'soot')
    m.face([(.022 * cos(j * tau / 10), .425 + .022 * sin(j * tau / 10), .344)
            for j in range(10)], 'soot')
    for x in (-.461, .461):
        m.box((x, .683, -.347), (.089, .220, .032), 'iron')
        m.tube([(x, .638, -.359), (x, .638, -.372)], [.024, .018], 'brass', n=8)

    # Raised lip surrounds a recessed velvet-dark cash tray; all four rails
    # follow the same clipped corners as the floating lid.
    rim = _octagon(.584, .363, .084, .781)
    lip = _octagon(.543, .322, .077, .781)
    floor = _octagon(.536, .315, .071, .750)
    _walls(m, _octagon(.582, .361, .085, .748), rim, 'brass')
    _walls(m, rim, lip, 'brass')
    _walls(m, lip, floor, 'iron')
    m.face(floor, 'leather')
    # Three banks of counted piles and some loose, offset large denominations.
    rng = Random(7301)
    for col in range(5):
        for row in range(3):
            x = (col - 2) * .184 + rng.uniform(-.021, .021)
            z = (row - 1) * .178 + rng.uniform(-.023, .023)
            _mint(m, x, .751, z, rng.uniform(.053, .074), rng.choice((1, 2, 3, 4)), (0, 0), rng)
    _mint(m, -.278, .750, .102, .084, 1, (.16, -.21), rng)
    _mint(m, .092, .750, -.086, .076, 1, (-.20, .16), rng)
    _lid(m)
