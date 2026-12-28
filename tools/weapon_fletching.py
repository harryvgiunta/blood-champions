"""Original Ironwood ranged props. All sculpture coordinates are in the live node's frame."""

from math import cos, sin, tau


_X = (1, 0, 0)
_SIDES = (-1, 1)
_BLUE = ('steel', (.35, .46, .56))
_OLD_GOLD = ('brass', .66)


def _shell(m, mat, rows, x=0):
    """Faceted sections along Z: (station, underside, crown, half breadth)."""
    rings = []
    for z, low, high, w in rows:
        b = min(.007, .32 * w, .23 * (high - low))
        rings.append([(x + u, v, z) for u, v in (
            (-w + b, low), (w - b, low), (w, low + b), (w, high - b),
            (w - b, high), (-w + b, high), (-w, high - b), (-w, low + b))])
    m.loft(mat, rings, smooth=False)


def _petal(m, mat, sign, profile, x=0, n=10, smooth=True):
    """Parallel XZ sections keep the ends planar even on strongly swept reliefs."""
    rings = []
    for y, z, width, depth in profile:
        rings.append([(x + width * cos(tau * i / n), sign * y, z + depth * sin(tau * i / n))
                      for i in range(n)])
    m.loft(mat, rings, smooth=smooth)


def _badge(m, x, y, z, radius, stone, metal='brass'):
    # Raised millegrain setting with a small, flat-cut centre on the outer cheek.
    side = 1 if x > 0 else -1
    m.tube(metal, [(x + side * d, y, z) for d in (-.005, .001, .003)],
           [radius, radius, radius * .79], 8, smooth=False)
    m.tube(stone, [(x + side * d, y, z) for d in (.002, .004, .006)],
           [radius * .66, radius * .64, radius * .34], 6, smooth=False)


def _palm(m, hide, thread, trim):
    m.tube(hide, [(0, y, 0) for y in (-.095, -.08, -.04, .04, .08, .095)],
           [.033, .0325, .032, .032, .0325, .033], 16, ref=_X)
    seam = []
    for i in range(113):
        a = tau * i / 16
        seam.append((.03255 * cos(a), -.082 + .164 * i / 112, .03255 * sin(a)))
    m.tube(thread, seam, .00145, 5)
    for side in _SIDES:
        _petal(m, trim, side, [(.079, 0, .032, .032), (.082, 0, .034, .034),
                               (.089, 0, .034, .034), (.092, 0, .032, .032)], n=16)
    _shell(m, trim, [(-.048, -.021, -.016, .009), (-.039, -.025, -.011, .026),
                     (-.018, -.024, -.012, .026), (-.009, -.021, -.016, .017)], .021)


def _twig(m):
    # A bent forest sapling bound with hemp cord and rawhide: gnarled, slender,
    # unvarnished wood with crude cord collars and zero metal fittings.
    m.tube('bark', [(0, y, 0) for y in (-.105, -.075, -.035, .0, .038, .078, .108)],
           [.021, .024, .026, .025, .027, .023, .019], 9, ref=_X)
    m.tube('leather', [(0, y, 0) for y in (-.072, -.04, .0, .04, .072)],
           [.027, .028, .0275, .028, .027], 10, ref=_X)
    seam = []
    for i in range(65):
        a = tau * i / 12
        seam.append((.0285 * cos(a), -.068 + .136 * i / 64, .0285 * sin(a)))
    m.tube('cord', seam, .0018, 5)
    for s in _SIDES:
        _petal(m, 'bark', s, [(.076, 0, .022, .022), (.092, .003, .024, .025),
                              (.112, .006, .021, .022), (.136, .009, .017, .018)], n=8)
        for y, z, r in ((.080, .001, .026), (.087, .002, .026), (.118, .007, .022)):
            _petal(m, 'cord', s, [(y, z, r, r), (y + .005, z, r, r)], n=8)
        # Small snipped twig nub near the riser for unmistakable sapling silhouette.
        if s > 0:
            m.tube('bark', [(.012, .095, .004), (.029, .112, .014), (.038, .122, .018)],
                   [.008, .005, .003], 6, False)
            m.tube('ash', [(.037, .121, .0175), (.040, .124, .019)], .0028, 6)


def _short(m):
    # Honey ash, a pip of dark horn and a paired flax border like a hazelnut cup.
    _palm(m, 'leather', ('cord', .54), _OLD_GOLD)
    for s in _SIDES:
        _petal(m, 'ash', s, [(.087, 0, .033, .033), (.097, .004, .037, .039),
                              (.113, .007, .041, .044), (.129, .010, .036, .038),
                              (.150, .012, .029, .030)], n=12)
        _petal(m, 'leather', s, [(.123, .009, .039, .041), (.132, .011, .036, .038),
                                  (.144, .012, .032, .034)], n=12)
        for y, z, r in ((.124, .009, .040), (.139, .012, .034)):
            _petal(m, 'cord', s, [(y, z, r, r + .002), (y + .004, z, r - .001, r + .001)], n=12)
        _petal(m, 'ash', s, [(.096, -.021, .016, .010), (.114, -.033, .027, .015),
                              (.14, -.034, .017, .010), (.17, -.023, .003, .003)], n=8)
        _petal(m, _OLD_GOLD, s, [(.1, -.033, .001, .002), (.114, -.046, .009, .004),
                                  (.146, -.042, .002, .002)], n=4, smooth=False)
        for side in _SIDES:
            _badge(m, side * .039, s * .11, .005, .009, 'char', 'bone')


def _recurve(m):
    # A kingfisher's swept ivory pinions framing a pierced crescent of blue-green.
    _palm(m, 'teal', ('leather', .72), 'bone')
    for s in _SIDES:
        _petal(m, 'teal', s, [(.076, .007, .031, .034), (.091, .025, .036, .053),
                               (.119, .051, .041, .052), (.144, .073, .036, .043),
                               (.161, .083, .029, .033)], n=12)
        _petal(m, 'brass', s, [(.115, .048, .042, .054), (.119, .051, .043, .055),
                                (.125, .056, .041, .053)], n=12)
        _petal(m, 'bone', s, [(.083, -.016, .018, .014), (.105, -.027, .033, .021),
                               (.137, -.034, .029, .019), (.179, -.028, .022, .012),
                               (.215, -.014, .012, .008), (.246, .014, .002, .002)])
        _petal(m, 'teal', s, [(.103, -.043, .010, .003), (.134, -.049, .021, .008),
                               (.176, -.038, .014, .005), (.222, -.014, .001, .001)], n=8)
        # The inner fork turns back into the scalloped cuff; its outline stays
        # separate from the animated contour outside the hand.
        for side in _SIDES:
            m.tube('bone', [(side * x, s * y, z) for x, y, z in (
                (.025, .103, -.023), (.034, .119, .006), (.033, .139, .034),
                (.024, .158, .046), (.014, .185, .038), (.009, .207, .011),
                (.006, .217, -.014))], [.009, .012, .011, .009, .006, .004, .003], 8)
            _badge(m, side * .032, s * .114, -.026, .012, 'teal')
        m.tube('brass', [(0, s * y, z) for y, z in ((.10, -.046), (.134, -.057),
                                                    (.176, -.043), (.211, -.024))],
               [.002, .003, .002, .0008], 6)


def _long(m):
    # Twin heraldic crowns, dark wood showing between the red panels and tracery.
    _palm(m, 'red', 'leather', 'brass')
    for s in _SIDES:
        _petal(m, ('oak', .76), s, [(.088, 0, .033, .033), (.102, .006, .042, .045),
                                    (.132, .010, .045, .049), (.15, .012, .036, .039),
                                    (.175, .016, .030, .031)], n=12)
        _petal(m, 'red', s, [(.099, .005, .042, .045), (.115, .008, .046, .050),
                              (.133, .010, .046, .050), (.144, .011, .041, .045)], n=12)
        for y, z, r in ((.096, .005, .043), (.142, .012, .043), (.158, .014, .036)):
            _petal(m, 'brass', s, [(y, z, r, r + .004), (y + .005, z, r, r + .004),
                                    (y + .008, z, r - .003, r + .001)], n=12, smooth=False)
        _petal(m, 'brass', s, [(.091, -.024, .011, .008), (.122, -.041, .032, .024),
                                (.151, -.039, .024, .019), (.204, -.020, .002, .002)], n=6, smooth=False)
        _petal(m, 'red', s, [(.104, -.050, .002, .002), (.123, -.062, .021, .007),
                              (.150, -.054, .013, .006), (.183, -.036, .001, .001)], n=4, smooth=False)
        for side in _SIDES:
            _badge(m, side * .045, s * .121, .009, .015, 'red')
            m.tube(_OLD_GOLD, [(side * x, s * y, z) for x, y, z in (
                (.035, .106, -.016), (.039, .132, -.021), (.034, .157, -.014),
                (.027, .174, .002), (.024, .185, -.002))], [.005, .008, .006, .004, .001], 7)


def _tip(m, shell, border, inset, r, curve, facets):
    # +Y along the last posed segment. The waist at zero marks the cord socket.
    _petal(m, shell, 1, [(-.038, 0, .92*r, .94*r), (-.031, 0, r, r),
                         (-.017, 0, .97*r, r), (-.004, 0, .85*r, .86*r),
                         (.002, 0, .84*r, .86*r), (.008, .2*curve, .91*r, .95*r),
                         (.016, .65*curve, .59*r, .62*r), (.021, curve, .16*r, .18*r)],
           n=facets, smooth=facets > 8)
    _petal(m, border, 1, [(-.036, 0, r, r), (-.033, 0, 1.07*r, 1.07*r),
                          (-.028, 0, 1.07*r, 1.07*r), (-.026, 0, r, r)], n=facets)
    _petal(m, inset, 1, [(-.025, 0, 1.01*r, 1.01*r), (-.018, 0, r, 1.02*r)], n=facets)
    for side in _SIDES:
        _petal(m, border, 1, [(-.022, 0, .14*r, .10*r), (-.013, 0, .16*r, .39*r),
                              (-.004, 0, .06*r, .06*r)], x=side*.91*r, n=4, smooth=False)


def _furniture(m, auto):
    # Shared contact silhouettes. The fore-end has a broad flat underside at
    # the support palm and the front hide roll reaches the curling fingertip.
    metal = _BLUE if auto else 'iron'
    hide = 'teal' if auto else 'leather'
    trim = 'steel' if auto else 'brass'
    _shell(m, 'oak' if auto else ('oak', .78), [
        (-.455, -.044, -.013, .022), (-.424, -.054, -.012, .029),
        (-.345, -.058 if auto else -.073, -.012, .034), (-.305, -.064, -.012, .037),
        (-.223, -.049 if auto else -.062, -.012, .034), (-.126, -.052, -.012, .031),
        (-.065, -.065, -.012, .036), (.042, -.065, -.012, .036),
        (.090, -.058, -.012, .033), (.182, -.053, -.009, .032)])
    _shell(m, metal, [(-.46, -.033, -.009, .024), (-.442, -.024, -.009, .026),
                      (-.365, -.02, -.009, .026), (.024, -.02, -.009, .026),
                      (.095, -.029, -.004, .031)])
    for side in _SIDES:
        _shell(m, 'steel', [(-.454, -.014, -.006, .004), (-.43, -.015, -.003, .006),
                            (.032, -.015, -.003, .006), (.066, -.014, -.006, .005)], side * .015)
    for j in range(4):
        z = -.042 + .020 * j
        _shell(m, hide if j % 2 == 0 else (hide, .78), [
            (z, -.068, -.014, .037), (z+.003, -.071, -.013, .040),
            (z+.017, -.071, -.013, .040), (z+.020, -.068, -.014, .037)])
    for z in (-.054, .041):
        _shell(m, trim, [(z, -.067, -.013, .037), (z+.003, -.069, -.011, .039),
                         (z+.009, -.067, -.013, .037)])
    _shell(m, metal, [(.064, -.048, -.009, .031), (.088, -.063, .002, .039),
                      (.164, -.062, .003, .039), (.198, -.054, .001, .035),
                      (.228, -.044, -.006, .028)])
    _petal(m, hide, -1, [(.046, .159, .023, .027), (.065, .167, .024, .025),
                          (.082, .178, .021, .021), (.116, .194, .022, .023),
                          (.143, .208, .024, .026), (.151, .212, .022, .022)], n=12)
    _petal(m, metal, -1, [(.139, .206, .024, .026), (.146, .21, .026, .028),
                           (.155, .212, .024, .026), (.159, .212, .018, .021)])
    _petal(m, trim, -1, [(.144, .209, .026, .028), (.148, .211, .027, .029)])
    _petal(m, 'steel', -1, [(.052, .146, .006, .009), (.076, .151, .006, .006),
                             (.088, .150, .0055, .005), (.101, .142, .005, .003)], n=8)
    m.tube(metal, [(0, y, z) for y, z in ((-.055, .103), (-.075, .101), (-.098, .111),
                                           (-.113, .134), (-.118, .164), (-.111, .184))],
           [(.013, .008), (.011, .006), (.009, .005), (.009, .005), (.010, .005), (.013, .007)],
           8, ref=_X)
    for side in _SIDES:
        _badge(m, side*.039, -.032, .155, .011, 'iron', trim)
        m.tube(trim, [(side*.038, -.022, .086), (side*.04, -.018, .113),
                      (side*.04, -.018, .17), (side*.032, -.021, .206)], [.001, .003, .003, .001], 6)
    _shell(m, metal, [(.413, -.113, -.004, .038), (.423, -.125, .001, .043),
                      (.436, -.125, .001, .043), (.443, -.119, -.005, .038)])
    _shell(m, trim, [(.421, -.124, .0005, .043), (.425, -.126, .002, .044),
                     (.429, -.126, .002, .044)])


def _heavy(m):
    # The Hart: a broad saddle with a scalloped skirt and gilded red sun.
    _furniture(m, False)
    _shell(m, ('oak', .78), [(.187, -.049, -.009, .029), (.216, -.057, -.001, .033),
                             (.253, -.052, .002, .034), (.284, -.063, .003, .037),
                             (.318, -.093, .003, .039), (.352, -.111, .001, .039),
                             (.389, -.117, -.001, .039), (.427, -.114, -.007, .038)])
    _shell(m, 'red', [(.268, -.012, .001, .024), (.294, -.023, .011, .039),
                      (.326, -.026, .014, .041), (.389, -.024, .012, .041),
                      (.411, -.012, .001, .033)])
    _shell(m, 'iron', [(.208, -.044, -.005, .036), (.229, -.056, .005, .041),
                       (.25, -.053, .006, .042), (.27, -.035, -.004, .04)])
    _shell(m, 'iron', [(-.365, -.06, -.011, .036), (-.341, -.079, -.008, .052),
                       (-.318, -.082, -.006, .063), (-.295, -.073, -.009, .056),
                       (-.264, -.055, -.011, .036)])
    for side in _SIDES:
        _shell(m, 'bone', [(-.345, -.028, -.001, .006), (-.332, -.043, .024, .016),
                           (-.312, -.049, .029, .018), (-.293, -.041, .016, .016),
                           (-.279, -.032, -.008, .006)], side*.049)
        _badge(m, side*.065, -.019, -.316, .019, 'iron')
        # A swept horn and a short tine turning toward the cheek.
        m.tube('bone', [(side*x, y, z) for x, y, z in (
            (.048, -.044, -.323), (.061, -.057, -.298), (.063, -.064, -.269),
            (.056, -.061, -.237), (.046, -.047, -.202), (.035, -.030, -.177))],
            [.014, .016, .013, .009, .005, .0015], 9)
        m.tube('bone', [(side*.061, -.062, -.272), (side*.055, -.041, -.254),
                        (side*.047, -.026, -.232)], [.009, .006, .001], 8)
        m.tube('brass', [(side*x, y, z) for x, y, z in (
            (.035, -.032, -.301), (.038, -.03, -.239), (.034, -.026, -.146),
            (.036, -.033, -.068))], [.004, .003, .0025, .001], 6)
        _badge(m, side*.039, -.056, .358, .026, 'red')
        for j in range(8):
            a = tau * j / 8
            m.tube('brass', [(side*.0395, -.056 + r*cos(a), .358 + r*sin(a))
                             for r in (.023, .029, .037 if j % 2 else .047)],
                   [.002, .0045, .0008], 5, smooth=False)
        m.tube(_OLD_GOLD, [(side*x, y, z) for x, y, z in (
            (.035, -.041, .263), (.039, -.055, .291), (.04, -.086, .327),
            (.04, -.103, .365), (.039, -.105, .422))], [.001, .003, .004, .004, .003], 6)


def _auto(m):
    # The Swift: daylight through the tail and staggered slashes of silver.
    _furniture(m, True)
    _shell(m, 'oak', [(.18, -.055, -.009, .031), (.207, -.058, .002, .036),
                      (.243, -.042, .004, .032), (.295, -.032, .005, .030),
                      (.383, -.045, .001, .036), (.409, -.081, -.003, .038),
                      (.426, -.098, -.006, .037)])
    _shell(m, 'teal', [(.254, -.012, .003, .026), (.29, -.023, .013, .035),
                       (.367, -.025, .012, .038), (.399, -.019, .002, .034)])
    _shell(m, _BLUE, [(.198, -.051, -.022, .031), (.242, -.066, -.039, .027),
                      (.306, -.091, -.074, .021), (.377, -.108, -.085, .027),
                      (.403, -.118, -.053, .037), (.423, -.118, -.032, .038)])
    _shell(m, 'iron', [(-.416, -.045, -.011, .029), (-.351, -.063, -.009, .039),
                       (-.324, -.064, -.008, .052), (-.298, -.067, -.008, .053),
                       (-.269, -.061, -.011, .039), (-.143, -.043, -.012, .033)])
    _shell(m, _BLUE, [(-.012, .016, .039, .018), (.014, .013, .064, .026),
                      (.053, .011, .076, .029), (.128, .008, .073, .029),
                      (.159, .001, .054, .026), (.183, -.007, .023, .021)])
    _shell(m, 'teal', [(.008, .046, .059, .021), (.049, .06, .080, .030),
                       (.123, .058, .078, .03), (.156, .042, .057, .024)])
    for z in (.044, .113):
        _shell(m, 'brass', [(z, .012, .078, .030), (z+.004, .012, .082, .032),
                            (z+.012, .012, .081, .032), (z+.015, .012, .076, .030)])
    for side in _SIDES:
        _shell(m, _BLUE, [(-.35, -.03, -.012, .007), (-.329, -.047, .018, .014),
                          (-.313, -.045, .021, .015), (-.29, -.037, .012, .012),
                          (-.267, -.026, -.014, .004)], side*.038)
        _badge(m, side*.052, -.014, -.313, .013, 'teal')
        _shell(m, 'teal', [(-.296, -.048, -.019, .008), (-.263, -.053, -.016, .009),
                           (-.174, -.041, -.018, .006), (-.136, -.024, -.02, .003)], side*.033)
        for j in range(4):
            z = -.273 + .024*j
            m.tube('steel', [(side*x, y, z+d) for x, y, d in (
                (.038, -.018, 0), (.042, -.026, .004), (.041, -.039, .014),
                (.035, -.049, .016))], [.002, .004, .003, .002], 5, smooth=False)
        for j in range(3):
            z = .068 + .016*j
            m.tube('iron', [(side*.029, .026, z), (side*.030, .047, z+.008),
                            (side*.029, .058, z+.008)], [.002, .005, .002], 6)
        _badge(m, side*.033, -.025, .219, .015, 'teal', 'steel')
        m.tube('brass', [(side*x, y, z) for x, y, z in (
            (.029, -.054, .237), (.021, -.081, .307), (.027, -.096, .376),
            (.039, -.088, .414))], [.001, .003, .003, .001], 6)
    # Narrow arch behind the nock; the lower edge of the crest remains open.
    for side in _SIDES:
        _shell(m, 'iron', [(.043, -.014, .019, .004), (.066, -.018, .036, .009),
                           (.113, -.018, .032, .009), (.138, -.014, .018, .006)], side*.026)


def _wheel(m, x, side, auto):
    # Openwork silhouette in the YZ plane. X is the animation axis, never baked in.
    count = 5 if auto else 6
    radius = .034 if auto else .038
    rim = [(x, radius*cos(tau*i/20), radius*sin(tau*i/20)) for i in range(20)]
    m.tube('brass' if auto else 'iron', rim + [rim[0]], [(.006, .005)]*21,
           8, caps=False, ref=_X)
    for i in range(count):
        a = tau*i/count
        m.tube(_BLUE if auto else 'brass', [
            (x, r*cos(a + side*d), r*sin(a + side*d))
            for r, d in ((.008, 0), (.019, .22), (radius, .28))],
            [.005, .0035, .005], 6, smooth=False)
    m.tube('iron', [(x + side*d, 0, 0) for d in (-.019, -.006, .006, .008)],
           [.009, .014, .014, .011], 10)
    _badge(m, x + side*.007, 0, 0, .010, 'teal' if auto else 'red')
    if not auto:
        m.tube('brass', [(x+side*.005, y, z) for _, y, z in rim + [rim[0]]],
               .002, 5, caps=False, ref=_X)
    if side > 0:
        length = .036 if auto else .054
        m.tube('brass', [(x+.007, 0, 0), (x+.011, -.019, .004), (x+.012, -length, 0)],
               [.007, .005, .007], 7)
        m.tube('leather', [(x+d, -length, 0) for d in (.011, .018, .029, .034)],
               [.006, .010, .009, .005], 9)
        m.tube('brass', [(x+.029, -length, 0), (x+.033, -length, 0)], [.0095, .008], 8)


def _winch(m, auto):
    if auto:
        _wheel(m, 0, 1, True)
    else:
        m.tube('iron', [(-.063, 0, 0), (.063, 0, 0)], .008, 10)
        for side in _SIDES:
            _wheel(m, .070*side, side, False)
            m.tube(_OLD_GOLD, [(side*x, 0, 0) for x in (.043, .046, .051, .057, .06)],
                   [.016, .022, .019, .019, .022], 12)


def _feather(m, angle, bolt, pigment):
    # Each feather has a solid, cambered section. Skew the outer stations back
    # into pennants; short steps in the crest create actual notches in profile.
    r = .009 if bolt else .005
    length = .082 if bolt else .103
    height = .022 if bolt else .031
    start = .027 if bolt else .032
    def point(t, h, across=0):
        a = angle + (.065*t if bolt else .14*t)
        radial = r + height*h
        return (radial*cos(a) - across*sin(a), radial*sin(a) + across*cos(a),
                -start - length*(t - .11*h))

    def section(t, h):
        return [point(t, -.035, -.0012), point(t, -.035, .0012),
                point(t, .53*h, .0016), point(t, h, .0006),
                point(t, h, -.0006), point(t, .53*h, -.0008)]

    pattern = ((0, .04), (.13, .90), (.21, 1), (.28, .98), (.31, .85),
               (.34, .96), (.41, .93), (.57, .82), (.60, .67), (.63, .76),
               (.78, .55), (.89, .31), (1, .035))
    sections = [section(t, h) for t, h in pattern]
    for begin, end, mat in ((0, 2, pigment), (2, 5, 'char'), (5, 6, 'linen'), (6, 12, pigment)):
        m.loft(mat, sections[begin:end+1], smooth=False, caps=False)
    # Close just the two exposed ends, leaving no internal colour-change faces.
    # Across x radial = -Z; reverse at the nock so its face points back.
    m.face(pigment, sections[0][::-1])
    m.face(pigment, sections[-1])
    m.tube('cord', [point(t, .012) for t in (0, .35, .7, 1)], .00145, 5)


def _ammo(m, bolt):
    end = .62 if bolt else .98
    r = .0095 if bolt else .005
    neck = .11 if bolt else .136
    m.tube('bone' if bolt else 'ash', [(0, 0, -.009), (0, 0, -neck), (0, 0, .068-end)],
           [r*.94, r, r], 10)
    m.tube('iron' if bolt else 'bone', [(0, 0, z) for z in (0, -.004, -.013, -.022)],
           [r, r*1.13, r, r*1.09], 10)
    for i, mat in enumerate(('red', 'linen') if bolt else ('linen', 'red', 'linen')):
        _feather(m, i*tau/(2 if bolt else 3) + (.0 if bolt else tau/4), bolt, mat)
    for z in (-.023, -neck, .099-end):
        m.band('red' if bolt else 'teal', z+.005, z-.005, r+.001, 10)
        m.wrap('cord', z+.004, z-.004, r+.0011, 3, thickness=.00085, n=10)
    m.tube('iron', [(0, 0, d-end) for d in (.095, .084, .072, .052)],
           [r*1.06, r+.002, .010, .008], 10)
    m.band('brass', .091-end, .085-end, r+.0025, 10)
    # A stout four-facet blue quarrel versus a bright, leaf-shaped arrow.
    profile = ((.075, .009, .009), (.061, .016, .014), (.029, .012, .009),
               (0, .003, .0006)) if bolt else (
        (.074, .006, .006), (.065, .018, .006), (.056, .020, .006),
        (.035, .016, .005), (0, .0006, .0006))
    rings = []
    for d, w, h in profile:
        rings.append([(x, y, d-end) for x, y in ((w, 0), (.72*w, .51*h), (0, h),
                      (-.72*w, .51*h), (-w, 0), (-.72*w, -.51*h), (0, -h), (.72*w, -.51*h))])
    m.loft('steel' if bolt else 'edge', rings, smooth=False)
    m.loft(_BLUE if bolt else 'brass', [[(w*.26, 0, d-end), (0, h*1.27, d-end),
                                         (-w*.26, 0, d-end), (0, -h*1.27, d-end)]
                                        for d, w, h in profile[:-1]] + [
        [(.0005, 0, .009-end), (0, .002, .009-end), (-.0005, 0, .009-end), (0, -.002, .009-end)]],
           smooth=False)


def build(make):
    for item, sculpt, tip in (
        ('bow_short', _short, ('ash', 'bone', 'leather', .0165, -.003, 10)),
        ('bow_recurve', _recurve, ('bone', 'brass', 'teal', .017, -.011, 12)),
        ('bow_long', _long, ('brass', 'iron', 'red', .0175, -.006, 8)),
        ('xbow_heavy', _heavy, ('bone', 'iron', 'brass', .0175, -.004, 8)),
        ('xbow_auto', _auto, ('brass', _BLUE, 'teal', .0115, -.005, 6)),
        ('bow_twig', _twig, ('bark', 'cord', 'ash', .012, -.002, 7)),
    ):
        sculpt(make(item))
        _tip(make(item + '_tip'), *tip)
    _winch(make('xbow_heavy_winch'), False)
    _winch(make('xbow_auto_winch'), True)
    _ammo(make('arrow'), False)
    _ammo(make('bolt'), True)
